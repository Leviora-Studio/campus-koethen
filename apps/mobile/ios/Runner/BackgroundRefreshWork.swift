import BackgroundTasks
import Flutter
import Foundation
import UIKit
import UserNotifications
import flutter_local_notifications
import flutter_secure_storage_darwin
import shared_preferences_foundation

/// Generic local background refresh (ADR-0001, addendum of 05.12.2026).
///
/// BGAppRefreshTask starts a headless engine at `backgroundRefreshEntryPoint`
/// whenever iOS grants time. No push service, no token, no server side.
final class BackgroundRefreshWork {
  private let channelName = "campus_koethen/background_refresh"
  private let enabledKey = "backgroundRefresh.enabled"
  private let talkBlockedKey = "backgroundRefresh.talkDeliveryBlocked"
  private let talkPayloadPrefix = "v1|talk.message|"
  private let identifier = "\(Bundle.main.bundleIdentifier!).background-refresh"
  private var active: Run?
  private var talkGeneration: UInt64 = 0
  private let talkDeliveries = DispatchGroup()

  private final class Run {
    let engine = FlutterEngine(name: "background-refresh", project: nil, allowHeadlessExecution: true)
    var task: BGAppRefreshTask?
    var timeout: DispatchWorkItem?
    var talkGeneration: UInt64?

    init(task: BGAppRefreshTask?) { self.task = task }
  }

  private var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
  private var talkBlocked: Bool { UserDefaults.standard.bool(forKey: talkBlockedKey) }

  /// iOS can ask to present a previously submitted request after sign-out began.
  func suppressesForegroundPresentation(of notification: UNNotification) -> Bool {
    let payload = notification.request.content.userInfo["payload"] as? String
    return talkBlocked && payload?.hasPrefix(talkPayloadPrefix) == true
  }

  func register() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
      guard let refresh = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      self.handle(refresh)
    }
  }

  func attach(to messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return result(FlutterMethodNotImplemented) }
        switch call.method {
        case "configure":
          self.configure(enabled: call.arguments as? Bool == true)
          result(nil)
        case "setTalkNotificationDelivery":
          self.talkGeneration &+= 1
          UserDefaults.standard.set(call.arguments as? Bool != true, forKey: self.talkBlockedKey)
          result(nil)
        case "drainTalkNotificationDelivery":
          self.talkDeliveries.notify(queue: .main) { result(nil) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private func configure(enabled: Bool) {
    UserDefaults.standard.set(enabled, forKey: enabledKey)
    guard enabled else {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
      return
    }
    BGTaskScheduler.shared.getPendingTaskRequests { requests in
      DispatchQueue.main.async {
        if !requests.contains(where: { $0.identifier == self.identifier }) { self.schedule() }
      }
    }
  }

  private func schedule() {
    guard enabled else { return }
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    // Background App Refresh can be off in the system settings; the request
    // is reconciled on the next foreground activation.
    try? BGTaskScheduler.shared.submit(request)
  }

  private func handle(_ task: BGAppRefreshTask) {
    schedule()
    guard UIApplication.shared.applicationState != .active, active == nil, enabled else {
      task.setTaskCompleted(success: true)
      return
    }
    let run = Run(task: task)
    active = run
    task.expirationHandler = { [weak self, weak run] in
      DispatchQueue.main.async {
        if let run { self?.finish(run, success: false) }
      }
    }
    guard run.engine.run(withEntrypoint: "backgroundRefreshEntryPoint") else {
      finish(run, success: false)
      return
    }
    registerPlugins(for: run)
    FlutterMethodChannel(name: channelName, binaryMessenger: run.engine.binaryMessenger)
      .setMethodCallHandler { [weak self, weak run] call, result in
        guard let self, let run else { return result(FlutterMethodNotImplemented) }
        switch call.method {
        case "begin":
          result(self.enabled)
        case "beginTalkNotificationDelivery":
          if self.active === run && run.talkGeneration == nil {
            run.talkGeneration = self.talkGeneration
          }
          result(self.talkDeliveryCurrent(run))
        case "isTalkNotificationDeliveryCurrent":
          result(self.talkDeliveryCurrent(run))
        case "finish":
          result(nil)
          DispatchQueue.main.async { self.finish(run, success: call.arguments as? Bool == true) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    let timeout = DispatchWorkItem { [weak self, weak run] in
      if let run { self?.finish(run, success: false) }
    }
    run.timeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 27, execute: timeout)
  }

  private func registerPlugins(for run: Run) {
    let engine = run.engine
    if let registrar = engine.registrar(forPlugin: "FlutterSecureStorageDarwinPlugin") {
      FlutterSecureStorageDarwinPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "SharedPreferencesPlugin") {
      SharedPreferencesPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "FlutterLocalNotificationsPlugin") {
      let guarded = BackgroundNotificationRegistrar(registrar) { [weak self, weak run] call, result, plugin in
        guard let self, let run else { return result(nil) }
        self.handleNotification(call, result: result, plugin: plugin, run: run)
      }
      FlutterLocalNotificationsPlugin.register(with: guarded)
    }
  }

  private func talkDeliveryCurrent(_ run: Run) -> Bool {
    active === run && run.talkGeneration == talkGeneration && !talkBlocked
  }

  private func handleNotification(
    _ call: FlutterMethodCall, result: @escaping FlutterResult, plugin: FlutterPlugin, run: Run
  ) {
    guard let handle = plugin.handle else { return result(FlutterMethodNotImplemented) }
    guard call.method == "show",
          let args = call.arguments as? [String: Any],
          let payload = args["payload"] as? String,
          payload.hasPrefix(talkPayloadPrefix) else {
      handle(call, result)
      return
    }
    guard talkDeliveryCurrent(run), let id = args["id"] as? NSNumber else {
      result(nil)
      return
    }

    let generation = talkGeneration
    let pending = talkDeliveries
    pending.enter()
    handle(call) { [weak self, weak run] reply in
      DispatchQueue.main.async {
        defer { pending.leave() }
        guard let self else { return }
        if self.talkGeneration != generation || self.talkBlocked {
          // Wait for UNUserNotificationCenter's add completion even if the
          // headless engine stopped. The foreground can now clear the centre.
          let center = UNUserNotificationCenter.current()
          center.removePendingNotificationRequests(withIdentifiers: [id.stringValue])
          center.removeDeliveredNotifications(withIdentifiers: [id.stringValue])
        }
        if let run, self.active === run { result(reply) }
      }
    }
  }

  private func finish(_ run: Run, success: Bool) {
    guard active === run else { return }
    active = nil
    run.timeout?.cancel()
    run.engine.destroyContext()
    run.task?.setTaskCompleted(success: success)
  }
}

/// Keeps the plugin's notification format and tap handling. Only registration
/// of its background method handler is intercepted, on the platform main queue.
final class BackgroundNotificationRegistrar: NSObject, FlutterPluginRegistrar {
  private let base: FlutterPluginRegistrar
  private let intercept: (FlutterMethodCall, @escaping FlutterResult, FlutterPlugin) -> Void

  init(
    _ base: FlutterPluginRegistrar,
    intercept: @escaping (FlutterMethodCall, @escaping FlutterResult, FlutterPlugin) -> Void
  ) {
    self.base = base
    self.intercept = intercept
  }

  var engineIdentifier: Int64 { base.engineIdentifier }
  var viewController: UIViewController? { base.viewController }
  func messenger() -> FlutterBinaryMessenger { base.messenger() }
  func textures() -> FlutterTextureRegistry { base.textures() }
  func register(_ factory: FlutterPlatformViewFactory, withId id: String) {
    base.register(factory, withId: id)
  }
  func register(
    _ factory: FlutterPlatformViewFactory, withId id: String,
    gestureRecognizersBlockingPolicy policy: FlutterPlatformViewGestureRecognizersBlockingPolicy
  ) {
    base.register(factory, withId: id, gestureRecognizersBlockingPolicy: policy)
  }
  func publish(_ value: NSObject) { base.publish(value) }
  // Headless background plugins must never attach to foreground app/scene
  // delegates or overwrite UNUserNotificationCenter.current().delegate.
  func addApplicationDelegate(_ delegate: FlutterPlugin) {}
  func addSceneDelegate(_ delegate: FlutterSceneLifeCycleDelegate) {}
  func lookupKey(forAsset asset: String) -> String { base.lookupKey(forAsset: asset) }
  func lookupKey(forAsset asset: String, fromPackage package: String) -> String {
    base.lookupKey(forAsset: asset, fromPackage: package)
  }
  func valuePublished(byPlugin key: String) -> NSObject? { base.valuePublished(byPlugin: key) }
  func addMethodCallDelegate(_ delegate: FlutterPlugin, channel: FlutterMethodChannel) {
    channel.setMethodCallHandler { [intercept] call, result in
      intercept(call, result, delegate)
    }
  }
}
