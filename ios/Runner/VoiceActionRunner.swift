import AppIntents
import Flutter
import flutter_secure_storage_darwin
import shared_preferences_foundation

/// A question the Dart side answers. The raw values are
/// `VoiceQuestion.wireName` in Dart.
enum VoiceQuestion: String {
  case lastDive = "last_dive"
  case divesThisYear = "dives_this_year"
}

/// Dart always sends a sentence, also when it has to refuse. This is for when
/// nothing came back at all.
enum VoiceActionError: Error {
  case noAnswer
}

@available(iOS 16.0, *)
extension VoiceActionError: CustomLocalizedStringResourceConvertible {
  var localizedStringResource: LocalizedStringResource {
    "Submersion didn't answer. Open the app and try again."
  }
}

/// The sentence in what Dart sent, or nil when there is none.
func voiceAnswerText(from arguments: Any?) -> String? {
  guard let text = (arguments as? [String: Any])?["text"] as? String, !text.isEmpty else {
    return nil
  }
  return text
}

/// Asks Dart a question with no screen, one question at a time.
@MainActor
final class VoiceActionRunner {
  /// Starts `question` and calls back with what Dart sent. Returns what stops
  /// it.
  typealias Start = (VoiceQuestion, @escaping (Any?) -> Void) -> () -> Void

  static let shared = VoiceActionRunner(start: startVoiceActionEngine)

  private let start: Start
  private let timeout: TimeInterval
  private var previous: Task<String, Error>?

  /// Dart gives up after 10 seconds and says so, but counts only from when it
  /// runs. The rest is for starting the engine, which is slow on a busy phone.
  init(timeout: TimeInterval = 20, start: @escaping Start) {
    self.timeout = timeout
    self.start = start
  }

  func ask(_ question: VoiceQuestion) async throws -> String {
    let earlier = previous
    let task = Task { @MainActor in
      _ = try? await earlier?.value
      return try await run(question)
    }
    previous = task
    return try await task.value
  }

  private func run(_ question: VoiceQuestion) async throws -> String {
    var stop: (() -> Void)?
    defer { stop?() }
    return try await withCheckedThrowingContinuation { continuation in
      // The answer and the timeout both end the wait. Only the first counts.
      var waiting: CheckedContinuation<String, Error>? = continuation
      let finish: (String?) -> Void = { text in
        waiting?.resume(with: text.map { .success($0) } ?? .failure(VoiceActionError.noAnswer))
        waiting = nil
      }
      stop = start(question) { finish(voiceAnswerText(from: $0)) }
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(nil) }
    }
  }
}

/// Runs `voiceActionMain` in an engine of its own. The app may be closed, and
/// when it is open its engine is left alone.
///
/// Only the plugins that reading the logbook needs are registered. Several of
/// the others keep static state, which would be taken from the open app and
/// left pointing at this engine after it is gone.
@MainActor
private func startVoiceActionEngine(
  _ question: VoiceQuestion, onAnswer: @escaping (Any?) -> Void
) -> () -> Void {
  let engine = FlutterEngine(name: "voice-action", project: nil, allowHeadlessExecution: true)
  engine.run(
    withEntrypoint: "voiceActionMain",
    libraryURI: "package:submersion/features/voice_actions/voice_entry_point.dart",
    initialRoute: nil,
    entrypointArgs: [question.rawValue])
  if let registrar = engine.registrar(forPlugin: "SharedPreferencesPlugin") {
    SharedPreferencesPlugin.register(with: registrar)
  }
  if let registrar = engine.registrar(forPlugin: "FlutterSecureStorageDarwinPlugin") {
    FlutterSecureStorageDarwinPlugin.register(with: registrar)
  }
  FlutterMethodChannel(
    name: "app.submersion/voice_actions", binaryMessenger: engine.binaryMessenger
  ).setMethodCallHandler { call, result in
    result(nil)
    if call.method == "answer" { onAnswer(call.arguments) }
  }
  return { engine.destroyContext() }
}
