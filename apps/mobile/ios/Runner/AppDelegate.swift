import CoreNFC
import AVFoundation
import Flutter
import UIKit
import UserNotifications
// Nur fuer setPluginRegistrantCallback noetig — das Plugin registriert damit
// die Plugins im eigenen Isolate, wenn eine Benachrichtigung die App startet.
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let canteenCardReader = CanteenCardReader()
  private var moodleAudioBridge: MoodleAudioBridge?
  private let mailNotifications = MailNotificationWork()
  private let backgroundRefresh = BackgroundRefreshWork()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    mailNotifications.register()
    backgroundRefresh.register()
    // Ohne diese Zeile liefert iOS den Tap auf eine Benachrichtigung nicht an
    // die App aus; das Ziel-Routing bliebe still wirkungslos.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    mailNotifications.attach(to: messenger)
    backgroundRefresh.attach(to: messenger)
    FlutterMethodChannel(name: "campus_koethen/mensa_card", binaryMessenger: messenger)
      .setMethodCallHandler(canteenCardReader.handle)
    moodleAudioBridge = MoodleAudioBridge(messenger: messenger)
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    moodleAudioBridge?.stop()
    super.applicationWillResignActive(application)
  }
}

/// Plays data in memory without exposing Moodle files to the filesystem.
private final class MoodleAudioBridge {
  private let channel: FlutterMethodChannel
  private var player: AVAudioPlayer?
  private var session: String?

  func stop() { player?.stop(); player = nil; session = nil }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.erikengler.campuskoethen/moodle_audio", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result: result) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let id = args["id"] as? String, !id.isEmpty else {
      result(FlutterError(code: "invalid", message: "Invalid audio session", details: nil)); return
    }
    switch call.method {
    case "play":
      guard let bytes = args["bytes"] as? FlutterStandardTypedData,
            !bytes.data.isEmpty, bytes.data.count <= 25 * 1024 * 1024 else {
        result(FlutterError(code: "invalid", message: "Invalid audio data", details: nil)); return
      }
      player?.stop(); player = nil; session = nil
      do {
        let next = try AVAudioPlayer(data: bytes.data)
        guard next.prepareToPlay(), next.play() else {
          result(FlutterError(code: "playback", message: "Audio playback failed", details: nil)); return
        }
        player = next; session = id; result(nil)
      } catch { result(FlutterError(code: "playback", message: "Audio playback failed", details: nil)) }
    case "pause", "resume":
      guard session == id, let current = player else {
        result(FlutterError(code: "unavailable", message: "Audio is unavailable", details: nil)); return
      }
      if call.method == "pause" { current.pause(); result(nil) }
      else if current.play() { result(nil) }
      else { result(FlutterError(code: "playback", message: "Audio playback failed", details: nil)) }
    case "stop":
      if session == id { player?.stop(); player = nil; session = nil }
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }
}

/// Reads only the public balance file. The card identifier is never accessed.
private final class CanteenCardReader: NSObject, NFCTagReaderSessionDelegate {
  private var session: NFCTagReaderSession?
  private var pending: FlutterResult?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "scan":
      guard pending == nil else {
        result(FlutterError(code: "busy", message: nil, details: nil))
        return
      }
      guard NFCTagReaderSession.readingAvailable,
            let reader = NFCTagReaderSession(pollingOption: [.iso14443], delegate: self, queue: .main)
      else {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      pending = result
      session = reader
      let args = call.arguments as? [String: String]
      reader.alertMessage = args?["instructions"] ?? ""
      reader.begin()
    case "cancel":
      if let reader = session { finish(reader, error: "cancelled") }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

  func tagReaderSession(_ reader: NFCTagReaderSession, didInvalidateWithError error: Error) {
    let code: String
    switch (error as? NFCReaderError)?.code {
    case .readerSessionInvalidationErrorUserCanceled: code = "cancelled"
    case .readerSessionInvalidationErrorSessionTimeout: code = "timeout"
    default: code = "readFailed"
    }
    finish(reader, error: code, invalidate: false)
  }

  func tagReaderSession(_ reader: NFCTagReaderSession, didDetect tags: [NFCTag]) {
    guard reader === session else { return }
    guard tags.count == 1 else {
      reader.restartPolling()
      return
    }
    let tag = tags[0]
    guard case .miFare(let card) = tag, card.mifareFamily == .desfire else {
      finish(reader, error: "readFailed")
      return
    }
    reader.connect(to: tag) { [weak self] error in
      guard let self = self, reader === self.session else { return }
      guard error == nil else {
        self.finish(reader, error: "readFailed")
        return
      }
      // Select the InterCard purse, then get the value of its public file.
      let select = self.command(0x5A, data: [0x5F, 0x84, 0x15])
      card.sendMiFareISO7816Command(select) { data, sw1, sw2, error in
        guard reader === self.session else { return }
        guard error == nil, data.isEmpty, sw1 == 0x91, sw2 == 0 else {
          self.finish(reader, error: "readFailed")
          return
        }
        let getValue = self.command(0x6C, data: [1])
        card.sendMiFareISO7816Command(getValue) { data, sw1, sw2, error in
          guard error == nil, data.count == 4, sw1 == 0x91, sw2 == 0 else {
            self.finish(reader, error: "readFailed")
            return
          }
          self.finish(reader, value: data)
        }
      }
    }
  }

  private func command(_ instruction: UInt8, data: [UInt8]) -> NFCISO7816APDU {
    NFCISO7816APDU(
      instructionClass: 0x90, instructionCode: instruction,
      p1Parameter: 0, p2Parameter: 0, data: Data(data), expectedResponseLength: 256
    )
  }

  private func finish(
    _ reader: NFCTagReaderSession, value: Data? = nil,
    error: String = "readFailed", invalidate: Bool = true
  ) {
    guard reader === session, let result = pending else { return }
    pending = nil
    session = nil
    if invalidate { reader.invalidate() }
    if let value = value {
      result(FlutterStandardTypedData(bytes: value))
    } else {
      result(FlutterError(code: error, message: nil, details: nil))
    }
  }
}
