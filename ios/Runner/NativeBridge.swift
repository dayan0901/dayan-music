import AVFoundation
import Flutter
import ImageIO
import Network
import Speech
import UIKit

/// What Dayan needs from the iPhone itself, without a paid service: speech in
/// and out, voice messages, photos, and the kind of network.
/// The Android side is `NativeBridge.kt`; both answer the same calls.
final class NativeBridge: NSObject {
  static let shared = NativeBridge()

  private let network = NWPathMonitor()
  private let speaker = Speaker()
  private let recorder = VoiceRecorder()
  private var listener: Listener?

  func attach(_ messenger: FlutterBinaryMessenger) {
    network.start(queue: DispatchQueue(label: "dayan.network"))
    FlutterMethodChannel(name: "dayan/native", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "listen":
      listener?.finish(nil)
      let listener = Listener(
        language: arguments["language"] as? String,
        title: arguments["prompt"] as? String ?? "Dayan",
        done: arguments["done"] as? String ?? "OK",
        cancel: arguments["cancel"] as? String ?? "Cancel"
      ) { [weak self] answer in
        self?.listener = nil
        result(answer)
      }
      self.listener = listener
      listener.start()
    case "speak":
      speaker.speak(
        arguments["text"] as? String ?? "",
        language: arguments["language"] as? String ?? "en-IN",
        onDone: { result($0) }
      )
    case "isTelevision":
      result(false)
    case "isUnmetered":
      let path = network.currentPath
      result(path.status == .satisfied && !path.isExpensive && !path.isConstrained)
    case "startRecording":
      recorder.start { result($0) }
    case "stopRecording":
      result(recorder.stop())
    case "cancelRecording":
      recorder.cancel()
      result(nil)
    case "shrinkPhoto":
      let bytes = (arguments["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
      let maxSide = arguments["maxSide"] as? Int ?? 1600
      DispatchQueue.global(qos: .userInitiated).async {
        let photo = shrinkPhoto(bytes, maxSide: maxSide)
        DispatchQueue.main.async { result(photo) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// Lets the app record for a moment, and gives the sound back to the music.
private enum Sound {
  static func allowRecording() throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
    try session.setActive(true)
  }

  static func backToMusic() {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
  }

  static func askForMicrophone(_ onAnswer: @escaping (Bool) -> Void) {
    AVAudioSession.sharedInstance().requestRecordPermission { isAllowed in
      DispatchQueue.main.async { onAnswer(isAllowed) }
    }
  }
}

/// A smaller JPEG, turned the right way, without details such as the place.
private func shrinkPhoto(_ data: Data, maxSide: Int) -> [String: Any]? {
  let options: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: maxSide,
  ]
  guard let source = CGImageSourceCreateWithData(data as CFData, nil),
    let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
    let jpeg = UIImage(cgImage: picture).jpegData(compressionQuality: 0.8)
  else { return nil }
  return [
    "bytes": FlutterStandardTypedData(bytes: jpeg),
    "width": picture.width,
    "height": picture.height,
  ]
}

/// Records short voice messages, small enough for a slow connection.
private final class VoiceRecorder {
  private var recorder: AVAudioRecorder?

  func start(_ onAnswer: @escaping (Any) -> Void) {
    cancel()
    Sound.askForMicrophone { [weak self] isAllowed in
      guard let self, isAllowed else { return onAnswer(false) }
      do {
        try Sound.allowRecording()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("voice.m4a")
        let recorder = try AVAudioRecorder(
          url: file,
          settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48000,
          ])
        guard recorder.record() else {
          Sound.backToMusic()
          return onAnswer(FlutterError(code: "failed", message: nil, details: nil))
        }
        self.recorder = recorder
        onAnswer(true)
      } catch {
        Sound.backToMusic()
        onAnswer(
          FlutterError(code: "failed", message: error.localizedDescription, details: nil))
      }
    }
  }

  /// The path and length, or nil when nothing was recorded.
  func stop() -> [String: Any]? {
    guard let recorder else { return nil }
    self.recorder = nil
    let length = Int(recorder.currentTime * 1000)
    recorder.stop()
    Sound.backToMusic()
    return length > 0 ? ["path": recorder.url.path, "milliseconds": length] : nil
  }

  func cancel() {
    guard let recorder else { return }
    self.recorder = nil
    recorder.stop()
    recorder.deleteRecording()
    Sound.backToMusic()
  }
}

/// Speaks short sentences with the best voice on the iPhone.
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
  private let synthesizer = AVSpeechSynthesizer()
  private var current: (utterance: AVSpeechUtterance, onDone: (Bool) -> Void)?

  override init() {
    super.init()
    synthesizer.delegate = self
  }

  /// Replaces whatever is being spoken. `onDone` is called exactly once.
  func speak(_ text: String, language: String, onDone: @escaping (Bool) -> Void) {
    let previous = current
    current = nil
    previous?.onDone(false)
    synthesizer.stopSpeaking(at: .immediate)

    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = bestVoice(for: language)
    current = (utterance, onDone)
    synthesizer.speak(utterance)
  }

  private func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
    let short = language.prefix(2)
    return AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix(short) }
      .max {
        ($0.quality.rawValue, $0.language == language ? 1 : 0)
          < ($1.quality.rawValue, $1.language == language ? 1 : 0)
      }
  }

  private func finish(_ utterance: AVSpeechUtterance, _ success: Bool) {
    DispatchQueue.main.async {
      guard let current = self.current, current.utterance === utterance else { return }
      self.current = nil
      current.onDone(success)
    }
  }

  func speechSynthesizer(_: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    finish(utterance, true)
  }

  func speechSynthesizer(_: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    finish(utterance, false)
  }
}

/// Listens to one request and shows the words as they are understood.
private final class Listener {
  private let recognizer: SFSpeechRecognizer?
  private let title: String
  private let done: String
  private let cancel: String
  private var onAnswer: ((Any?) -> Void)?

  private let engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var dialog: UIAlertController?
  private var silence: Timer?
  private var heard = ""

  init(
    language: String?, title: String, done: String, cancel: String,
    onAnswer: @escaping (Any?) -> Void
  ) {
    recognizer =
      language.flatMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
      ?? SFSpeechRecognizer()
    self.title = title
    self.done = done
    self.cancel = cancel
    self.onAnswer = onAnswer
  }

  func start() {
    SFSpeechRecognizer.requestAuthorization { [weak self] status in
      DispatchQueue.main.async {
        guard let self else { return }
        guard status == .authorized, self.recognizer?.isAvailable == true else {
          return self.fail("Speech recognition is not available")
        }
        Sound.askForMicrophone { isAllowed in
          isAllowed ? self.listen() : self.fail("The microphone is not allowed")
        }
      }
    }
  }

  private func listen() {
    guard onAnswer != nil, let recognizer else { return }
    do {
      try Sound.allowRecording()
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.shouldReportPartialResults = true
      self.request = request

      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      // Without a microphone the format is empty, and a tap would crash.
      guard format.sampleRate > 0, format.channelCount > 0 else {
        return fail("There is no microphone")
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        request.append(buffer)
      }
      engine.prepare()
      try engine.start()

      task = recognizer.recognitionTask(with: request) { [weak self] result, error in
        DispatchQueue.main.async { self?.update(result, error) }
      }
      showDialog()
      wait(8)
    } catch {
      fail(error.localizedDescription)
    }
  }

  private func update(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
    guard onAnswer != nil else { return }
    if let result {
      heard = result.bestTranscription.formattedString
      dialog?.message = heard
      if result.isFinal { return finish(heard) }
      wait(1.6)
    } else if error != nil {
      finish(heard)
    }
  }

  /// Answers when nothing more was said for a while.
  private func wait(_ seconds: TimeInterval) {
    silence?.invalidate()
    silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
      guard let self else { return }
      self.finish(self.heard)
    }
  }

  private func showDialog() {
    let dialog = UIAlertController(title: title, message: "…", preferredStyle: .alert)
    dialog.addAction(
      UIAlertAction(title: cancel, style: .cancel) { [weak self] _ in self?.finish(nil) })
    dialog.addAction(
      UIAlertAction(title: done, style: .default) { [weak self] _ in
        self?.finish(self?.heard)
      })
    self.dialog = dialog
    var top = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }
      .first?.rootViewController
    while let next = top?.presentedViewController { top = next }
    top?.present(dialog, animated: true)
  }

  private func fail(_ message: String) {
    finish(FlutterError(code: "unavailable", message: message, details: nil))
  }

  /// Stops everything and answers. Only the first call counts.
  func finish(_ answer: Any?) {
    guard let onAnswer else { return }
    self.onAnswer = nil
    silence?.invalidate()
    if engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    request?.endAudio()
    task?.cancel()
    dialog?.dismiss(animated: true)
    Sound.backToMusic()
    onAnswer(answer)
  }
}
