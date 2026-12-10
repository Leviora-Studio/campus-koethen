import CoreNFC
import AVFoundation
import Flutter
import ImageIO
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
  private let voiceRecorder = VoiceRecorder()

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

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    super.userNotificationCenter(center, willPresent: notification) { options in
      let suppressed =
        self.backgroundRefresh.suppressesForegroundPresentation(of: notification) ||
        self.mailNotifications.suppressesForegroundPresentation(of: notification)
      completionHandler(suppressed ? [] : options)
    }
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
    FlutterMethodChannel(name: "campus_koethen/photo_location", binaryMessenger: messenger)
      .setMethodCallHandler(PhotoLocation.handle)
    FlutterMethodChannel(name: "campus_koethen/voice_recorder", binaryMessenger: messenger)
      .setMethodCallHandler(voiceRecorder.handle)
    FlutterMethodChannel(name: "campus_koethen/backup_exclusion", binaryMessenger: messenger)
      .setMethodCallHandler(BackupExclusion.handle)
  }
}

/// Keeps a folder of the app out of the device backup (iCloud and computer),
/// contents included. Only folders inside the app's own Library directory.
private enum BackupExclusion {
  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "exclude", let path = call.arguments as? String else {
      result(FlutterMethodNotImplemented); return
    }
    let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
      .resolvingSymlinksInPath().standardizedFileURL.path
    var url = URL(fileURLWithPath: path, isDirectory: true)
      .resolvingSymlinksInPath().standardizedFileURL
    guard url.path.hasPrefix(library + "/") else {
      result(FlutterError(code: "outside", message: nil, details: nil)); return
    }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    do {
      try url.setResourceValues(values)
      result(nil)
    } catch {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
    }
  }
}

/// Records a chat voice message while the user holds the recording open:
/// AAC, mono, into a private temporary file that Dart sends or discards.
private final class VoiceRecorder {
  private var recorder: AVAudioRecorder?
  private var pendingStart: FlutterResult?
  private var startToken: UInt64 = 0
  private var deactivation: NSObjectProtocol?
  private var background: NSObjectProtocol?

  init() {
    // Nothing is recorded in the background: leaving the foreground cancels
    // and deletes any active recording immediately, matching MainActivity.onPause.
    // A pending permission prompt triggers willDeactivateNotification while the
    // system alert is visible, so only backgrounding aborts pendingStart.
    deactivation = NotificationCenter.default.addObserver(
      forName: UIScene.willDeactivateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.stopActiveRecording() }
    background = NotificationCenter.default.addObserver(
      forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.cancel() }
  }

  deinit {
    if let deactivation { NotificationCenter.default.removeObserver(deactivation) }
    if let background { NotificationCenter.default.removeObserver(background) }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start": start(result)
    case "stop": stop(result)
    case "cancel": cancel(); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func start(_ result: @escaping FlutterResult) {
    guard recorder == nil && pendingStart == nil else {
      result(FlutterError(code: "busy", message: nil, details: nil)); return
    }
    pendingStart = result
    startToken &+= 1
    let token = startToken
    let begin: (Bool) -> Void = { [weak self] granted in
      DispatchQueue.main.async {
        guard let self = self, self.startToken == token, let reply = self.pendingStart else { return }
        self.pendingStart = nil
        guard granted else { reply(FlutterError(code: "denied", message: nil, details: nil)); return }
        guard UIApplication.shared.applicationState != .background && self.recorder == nil else {
          reply(FlutterError(code: "cancelled", message: nil, details: nil)); return
        }
        self.begin(reply)
      }
    }
    if #available(iOS 17.0, *) {
      AVAudioApplication.requestRecordPermission(completionHandler: begin)
    } else {
      AVAudioSession.sharedInstance().requestRecordPermission(begin)
    }
  }

  private func begin(_ result: FlutterResult) {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("voice-\(UUID().uuidString)").appendingPathExtension("m4a")
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: 44_100,
      AVNumberOfChannelsKey: 1,
      AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
    ]
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
      try session.setActive(true)
      let next = try AVAudioRecorder(url: url, settings: settings)
      guard next.record() else { throw NSError(domain: "voice", code: 1) }
      recorder = next
      result(nil)
    } catch {
      try? FileManager.default.removeItem(at: url)
      release()
      result(FlutterError(code: "unavailable", message: nil, details: nil))
    }
  }

  private func stop(_ result: FlutterResult) {
    guard let current = recorder else {
      result(FlutterError(code: "unavailable", message: nil, details: nil)); return
    }
    let duration = current.currentTime
    current.stop()
    recorder = nil
    release()
    result(["path": current.url.path, "durationMs": Int(duration * 1000)])
  }

  func cancel() {
    startToken &+= 1
    if let reply = pendingStart {
      pendingStart = nil
      reply(FlutterError(code: "cancelled", message: nil, details: nil))
    }
    stopActiveRecording()
  }

  private func stopActiveRecording() {
    guard let current = recorder else { return }
    current.stop()
    current.deleteRecording()
    recorder = nil
    release()
  }

  private func release() {
    let session = AVAudioSession.sharedInstance()
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
    try? session.setCategory(.soloAmbient)
  }
}

/// Finds and removes the GPS metadata of a photo the user chose for a chat.
/// The cleaned copy is built in memory; nothing is written to disk.
private enum PhotoLocation {
  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String, !path.isEmpty else {
      result(FlutterError(code: "invalid", message: "Invalid path", details: nil)); return
    }
    let url = URL(fileURLWithPath: path)
    switch call.method {
    case "hasLocation":
      DispatchQueue.global(qos: .userInitiated).async {
        let found = hasLocation(url)
        DispatchQueue.main.async { result(found) }
      }
    case "withoutLocation":
      DispatchQueue.global(qos: .userInitiated).async {
        let data = withoutLocation(url)
        DispatchQueue.main.async {
          if let data = data { result(FlutterStandardTypedData(bytes: data)) }
          else { result(FlutterError(code: "failed", message: "Location not removed", details: nil)) }
        }
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  static func hasLocation(_ url: URL) -> Bool {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
    return hasLocation(source)
  }

  private static func hasLocation(_ source: CGImageSource) -> Bool {
    for index in 0..<CGImageSourceGetCount(source) {
      if let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
         let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any], !gps.isEmpty {
        return true
      }
      if let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil),
         hasXmpGps(metadata) {
        return true
      }
    }
    return false
  }

  private static func hasXmpGps(_ metadata: CGImageMetadata) -> Bool {
    var found = false
    let options = [kCGImageMetadataEnumerateRecursively: true] as CFDictionary
    CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, options) { path, tag in
      let pathLower = (path as String).lowercased()
      let nameLower = (CGImageMetadataTagCopyName(tag) as String?)?.lowercased() ?? ""
      if nameLower.hasPrefix("gps") || pathLower.contains(":gps") {
        found = true
        return false
      }
      return true
    }
    return found
  }

  private static let maxInputBytes: Int64 = 25 * 1024 * 1024
  private static let maxFrameCount = 16
  private static let maxDecodePixels: Int64 = 40_000_000

  /// Same format, GPS removed. First a lossless metadata rewrite; formats it
  /// does not support are re-encoded at high quality without GPS. The result
  /// is checked again, so `nil` means the location could not be removed.
  static func withoutLocation(_ url: URL) -> Data? {
    guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
          size > 0, Int64(size) <= maxInputBytes else {
      return nil
    }
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let type = CGImageSourceGetType(source) else { return nil }
    let count = CGImageSourceGetCount(source)
    guard count > 0, count <= maxFrameCount else { return nil }
    if let data = losslessCopy(source, type: type), isClean(data) { return data }
    if let data = reencodedCopy(source, type: type, count: count), isClean(data) { return data }
    return nil
  }

  private static func losslessCopy(_ source: CGImageSource, type: CFString) -> Data? {
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, type, CGImageSourceGetCount(source), nil)
    else { return nil }
    let options = [kCGImageMetadataShouldExcludeGPS: true] as CFDictionary
    guard CGImageDestinationCopyImageSource(destination, source, options, nil) else { return nil }
    return output as Data
  }

  private static func reencodedCopy(_ source: CGImageSource, type: CFString, count: Int) -> Data? {
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, type, count, nil) else { return nil }
    var totalPixels: Int64 = 0
    for index in 0..<count {
      guard let sourceProps = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let width = (sourceProps[kCGImagePropertyPixelWidth] as? NSNumber)?.int64Value,
            let height = (sourceProps[kCGImagePropertyPixelHeight] as? NSNumber)?.int64Value,
            width > 0, height > 0,
            width <= maxDecodePixels / height else {
        return nil
      }
      totalPixels += width * height
      guard totalPixels <= maxDecodePixels else { return nil }
      guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
      var properties: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: kCFNull as Any,
        kCGImageMetadataShouldExcludeGPS: true,
        kCGImageDestinationLossyCompressionQuality: 0.92,
      ]
      if let orientation = sourceProps[kCGImagePropertyOrientation] {
        properties[kCGImagePropertyOrientation] = orientation
      }
      CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    }
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }

  private static func isClean(_ data: Data) -> Bool {
    guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
    return !hasLocation(source)
  }
}

/// Plays data in memory without exposing the audio to the filesystem
/// (Moodle audio, chat voice messages). Tells Dart when a session ends.
private final class MoodleAudioBridge: NSObject, AVAudioPlayerDelegate {
  private let channel: FlutterMethodChannel
  private var player: AVAudioPlayer?
  private var session: String?

  /// Ends the current session and tells Dart, so its widget resets.
  func stop() {
    player?.stop(); player = nil
    if let ended = session { channel.invokeMethod("finished", arguments: ["id": ended]) }
    session = nil
  }

  private var deactivation: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.erikengler.campuskoethen/moodle_audio", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result: result) }
    // The app uses the scene life cycle, under which iOS no longer calls
    // applicationWillResignActive. Leaving the foreground stops playback, as
    // onPause does on Android.
    deactivation = NotificationCenter.default.addObserver(
      forName: UIScene.willDeactivateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.stop() }
  }

  deinit {
    if let deactivation { NotificationCenter.default.removeObserver(deactivation) }
  }

  func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
    if finished === player { stop() }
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
      stop()
      do {
        let next = try AVAudioPlayer(data: bytes.data)
        next.delegate = self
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
      if session == id { stop() }
      result(nil)
    case "probe":
      // The length only: a separate player that never plays and is dropped.
      guard let bytes = args["bytes"] as? FlutterStandardTypedData,
            !bytes.data.isEmpty, bytes.data.count <= 25 * 1024 * 1024,
            let probe = try? AVAudioPlayer(data: bytes.data), probe.duration > 0 else {
        result(FlutterError(code: "playback", message: "Audio cannot be played", details: nil)); return
      }
      result(Int(probe.duration * 1000))
    case "position":
      guard session == id, let current = player else { result(0); return }
      result(Int(current.currentTime * 1000))
    case "seek":
      guard session == id, let current = player, let ms = args["ms"] as? Int, ms >= 0 else {
        result(FlutterError(code: "unavailable", message: "Audio is unavailable", details: nil)); return
      }
      current.currentTime = min(Double(ms) / 1000, current.duration)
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
      DispatchQueue.main.async {
        guard let self = self, reader === self.session else { return }
        guard error == nil else {
          self.finish(reader, error: "readFailed")
          return
        }
        // Select the InterCard purse, then get the value of its public file.
        let select = self.command(0x5A, data: [0x5F, 0x84, 0x15])
        card.sendMiFareISO7816Command(select) { [weak self] data, sw1, sw2, error in
          DispatchQueue.main.async {
            guard let self = self, reader === self.session else { return }
            guard error == nil, data.isEmpty, sw1 == 0x91, sw2 == 0 else {
              self.finish(reader, error: "readFailed")
              return
            }
            let getValue = self.command(0x6C, data: [1])
            card.sendMiFareISO7816Command(getValue) { [weak self] data, sw1, sw2, error in
              DispatchQueue.main.async {
                guard let self = self, reader === self.session else { return }
                guard error == nil, data.count == 4, sw1 == 0x91, sw2 == 0 else {
                  self.finish(reader, error: "readFailed")
                  return
                }
                self.finish(reader, value: data)
              }
            }
          }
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
