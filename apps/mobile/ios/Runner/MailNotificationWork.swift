import BackgroundTasks
import Flutter
import Foundation
import UIKit
import UserNotifications
import flutter_local_notifications
import flutter_secure_storage_darwin
import shared_preferences_foundation

/// Coordinates foreground and background checks on the main queue.
final class MailNotificationWork {
  private let channelName = "campus_koethen/mail_notifications"
  private let generationKey = "mail.notificationJob.generation"
  private let mailPayloadPrefix = "v1|mail.new|"
  private let identifier = "\(Bundle.main.bundleIdentifier!).mail-refresh"
  private var active: Check?
  private var rerun = false
  private let mailDeliveries = DispatchGroup()

  private final class Check {
    let engine = FlutterEngine(name: "mail-notifications", project: nil, allowHeadlessExecution: true)
    let generation: String
    var task: BGAppRefreshTask?
    var timeout: DispatchWorkItem?

    init(generation: String, task: BGAppRefreshTask?) {
      self.generation = generation
      self.task = task
    }
  }

  private var generation: String? { UserDefaults.standard.string(forKey: generationKey) }

  /// iOS can ask to present a previously submitted mail request after sign-out began.
  func suppressesForegroundPresentation(of notification: UNNotification) -> Bool {
    let payload = notification.request.content.userInfo["payload"] as? String
    return generation == nil && payload?.hasPrefix(mailPayloadPrefix) == true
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
        case "check":
          self.start()
          result(nil)
        case "drainDelivery":
          self.mailDeliveries.notify(queue: .main) { result(nil) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private func configure(enabled: Bool) {
    guard enabled else {
      UserDefaults.standard.removeObject(forKey: generationKey)
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
      rerun = false
      if let running = active {
        finish(running, success: true)
      }
      return
    }
    if generation == nil {
      UserDefaults.standard.set(UUID().uuidString, forKey: generationKey)
      start()
    }
    BGTaskScheduler.shared.getPendingTaskRequests { requests in
      DispatchQueue.main.async {
        if !requests.contains(where: { $0.identifier == self.identifier }) { self.schedule() }
      }
    }
  }

  private func schedule() {
    guard generation != nil else { return }
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    // Background App Refresh can be unavailable in system settings. Reconcile
    // the request on the next foreground activation.
    try? BGTaskScheduler.shared.submit(request)
  }

  private func handle(_ task: BGAppRefreshTask) {
    schedule()
    guard UIApplication.shared.applicationState != .active else {
      task.setTaskCompleted(success: true)
      return
    }
    start(task: task)
  }

  private func start(task: BGAppRefreshTask? = nil) {
    guard let generation else {
      task?.setTaskCompleted(success: true)
      return
    }
    if let running = active {
      rerun = rerun || running.generation != generation
      if let task {
        running.task = task
        setExpiration(for: running)
      }
      return
    }
    let check = Check(generation: generation, task: task)
    active = check
    setExpiration(for: check)
    guard check.engine.run(withEntrypoint: "mailNotificationEntryPoint") else {
      finish(check, success: false)
      return
    }
    registerPlugins(for: check)
    FlutterMethodChannel(name: channelName, binaryMessenger: check.engine.binaryMessenger)
      .setMethodCallHandler { [weak self, weak check] call, result in
        guard let self, let check else { return result(FlutterMethodNotImplemented) }
        switch call.method {
        case "begin":
          result(check.generation == self.generation ? check.generation : nil)
        case "isCurrent":
          result((call.arguments as? String) == self.generation)
        case "finish":
          result(nil)
          DispatchQueue.main.async { self.finish(check, success: call.arguments as? Bool == true) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    let timeout = DispatchWorkItem { [weak self, weak check] in
      if let check { self?.finish(check, success: false) }
    }
    check.timeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 27, execute: timeout)
  }

  private func registerPlugins(for check: Check) {
    let engine = check.engine
    if let registrar = engine.registrar(forPlugin: "FlutterSecureStorageDarwinPlugin") {
      FlutterSecureStorageDarwinPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "SharedPreferencesPlugin") {
      SharedPreferencesPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "FlutterLocalNotificationsPlugin") {
      let guarded = BackgroundNotificationRegistrar(registrar) { [weak self, weak check] call, result, plugin in
        guard let self, let check else { return result(nil) }
        self.handleNotification(call, result: result, plugin: plugin, check: check)
      }
      FlutterLocalNotificationsPlugin.register(with: guarded)
    }
  }

  private func mailDeliveryCurrent(_ check: Check) -> Bool {
    active === check && check.generation == generation
  }

  private func handleNotification(
    _ call: FlutterMethodCall, result: @escaping FlutterResult, plugin: FlutterPlugin, check: Check
  ) {
    guard let handle = plugin.handle else { return result(FlutterMethodNotImplemented) }
    guard call.method == "show",
          let args = call.arguments as? [String: Any],
          let payload = args["payload"] as? String,
          payload.hasPrefix(mailPayloadPrefix) else {
      handle(call, result)
      return
    }
    guard mailDeliveryCurrent(check), let id = args["id"] as? NSNumber else {
      result(nil)
      return
    }

    let checkGeneration = check.generation
    let pending = mailDeliveries
    pending.enter()
    handle(call) { [weak self, weak check] reply in
      DispatchQueue.main.async {
        defer { pending.leave() }
        guard let self else { return }
        if self.generation != checkGeneration {
          let center = UNUserNotificationCenter.current()
          center.removePendingNotificationRequests(withIdentifiers: [id.stringValue])
          center.removeDeliveredNotifications(withIdentifiers: [id.stringValue])
        }
        if let check, self.active === check { result(reply) }
      }
    }
  }

  private func setExpiration(for check: Check) {
    check.task?.expirationHandler = { [weak self, weak check] in
      DispatchQueue.main.async {
        if let check { self?.finish(check, success: false) }
      }
    }
  }

  private func finish(_ check: Check, success: Bool) {
    guard active === check else { return }
    active = nil
    check.timeout?.cancel()
    check.engine.destroyContext()
    check.task?.setTaskCompleted(success: success)
    if rerun {
      rerun = false
      start()
    }
  }
}
