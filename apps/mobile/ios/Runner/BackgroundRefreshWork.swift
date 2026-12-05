import BackgroundTasks
import Flutter
import Foundation
import UIKit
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
  private let identifier = "\(Bundle.main.bundleIdentifier!).background-refresh"
  private var active: Run?

  private final class Run {
    let engine = FlutterEngine(name: "background-refresh", project: nil, allowHeadlessExecution: true)
    var task: BGAppRefreshTask?
    var timeout: DispatchWorkItem?

    init(task: BGAppRefreshTask?) { self.task = task }
  }

  private var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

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
    registerPlugins(on: run.engine)
    FlutterMethodChannel(name: channelName, binaryMessenger: run.engine.binaryMessenger)
      .setMethodCallHandler { [weak self, weak run] call, result in
        guard let self, let run else { return result(FlutterMethodNotImplemented) }
        switch call.method {
        case "begin":
          result(self.enabled)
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

  private func registerPlugins(on engine: FlutterEngine) {
    if let registrar = engine.registrar(forPlugin: "FlutterSecureStorageDarwinPlugin") {
      FlutterSecureStorageDarwinPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "SharedPreferencesPlugin") {
      SharedPreferencesPlugin.register(with: registrar)
    }
    if let registrar = engine.registrar(forPlugin: "FlutterLocalNotificationsPlugin") {
      FlutterLocalNotificationsPlugin.register(with: registrar)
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
