import BackgroundTasks
import Flutter
import Foundation
import UIKit
import flutter_local_notifications
import flutter_secure_storage_darwin
import shared_preferences_foundation

/// Coordinates foreground and background checks on the main queue.
final class MailNotificationWork {
  private let channelName = "campus_koethen/mail_notifications"
  private let generationKey = "mail.notificationJob.generation"
  private let identifier = "\(Bundle.main.bundleIdentifier!).mail-refresh"
  private var active: Check?
  private var rerun = false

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
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private func configure(enabled: Bool) {
    guard enabled else {
      UserDefaults.standard.removeObject(forKey: generationKey)
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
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
    registerPlugins(on: check.engine)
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
