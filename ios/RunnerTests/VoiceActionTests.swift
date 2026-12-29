import XCTest

@testable import Runner

@MainActor
final class VoiceActionTests: XCTestCase {
  func testTheSentenceIsReadFromTheAnswer() {
    XCTAssertEqual(voiceAnswerText(from: ["kind": "answered", "text": "Today."]), "Today.")
    for bad: Any? in [nil, "Today.", [String: Any](), ["text": ""], ["text": 3]] {
      XCTAssertNil(voiceAnswerText(from: bad))
    }
  }

  func testAnAnswerIsReturnedAndTheEngineStopped() async throws {
    var stopped = 0
    let runner = VoiceActionRunner { question, onAnswer in
      DispatchQueue.main.async {
        onAnswer(["text": question.rawValue])
        // A second answer must not resume the same wait twice.
        onAnswer(["text": "again"])
      }
      return { stopped += 1 }
    }
    let answer = try await runner.ask(.lastDive)
    XCTAssertEqual(answer, "last_dive")
    XCTAssertEqual(stopped, 1)
  }

  func testNoAnswerIsAnErrorAndTheEngineIsStopped() async {
    var stopped = 0
    let runner = VoiceActionRunner(timeout: 0.05) { _, _ in { stopped += 1 } }
    do {
      _ = try await runner.ask(.lastDive)
      XCTFail("expected an error")
    } catch {
      XCTAssertEqual(error as? VoiceActionError, .noAnswer)
    }
    XCTAssertEqual(stopped, 1)
  }

  func testASecondQuestionWaitsForTheFirst() async throws {
    var running = 0
    var most = 0
    let runner = VoiceActionRunner { question, onAnswer in
      running += 1
      most = max(most, running)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        onAnswer(["text": question.rawValue])
      }
      return { running -= 1 }
    }
    async let first = runner.ask(.lastDive)
    async let second = runner.ask(.divesThisYear)
    let answers = try await [first, second]
    XCTAssertEqual(answers, ["last_dive", "dives_this_year"])
    XCTAssertEqual(most, 1)
  }

  func testAQuestionAfterOneThatFailedIsStillAsked() async throws {
    var asked = 0
    let runner = VoiceActionRunner(timeout: 0.05) { _, onAnswer in
      asked += 1
      if asked == 2 { DispatchQueue.main.async { onAnswer(["text": "fine"]) } }
      return {}
    }
    _ = try? await runner.ask(.lastDive)
    let answer = try await runner.ask(.lastDive)
    XCTAssertEqual(answer, "fine")
  }
}
