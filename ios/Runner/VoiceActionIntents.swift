import AppIntents
import UIKit

/// What `lastDiveLink` is in Dart.
let lastDiveLink = URL(string: "submersion://last-dive")!

@available(iOS 16.0, *)
struct ShowLastDiveIntent: AppIntent {
  static var title: LocalizedStringResource = "Show my last dive"
  static var description = IntentDescription("Opens your most recent dive in Submersion.")
  static var openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    await UIApplication.shared.open(lastDiveLink)
    return .result()
  }
}

@available(iOS 16.0, *)
struct LastDiveIntent: AppIntent {
  static var title: LocalizedStringResource = "When did I last dive"
  static var description = IntentDescription("Says when and where your last dive was, how deep and how long.")
  static var authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let text = try await VoiceActionRunner.shared.ask(.lastDive)
    return .result(value: text, dialog: "\(text)")
  }
}

@available(iOS 16.0, *)
struct DivesThisYearIntent: AppIntent {
  static var title: LocalizedStringResource = "How many dives this year"
  static var description = IntentDescription("Says how many dives you've logged this year.")
  static var authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let text = try await VoiceActionRunner.shared.ask(.divesThisYear)
    return .result(value: text, dialog: "\(text)")
  }
}

/// What Siri listens for without any setup. Each phrase needs the app's name,
/// and its translations are in AppShortcuts.strings under the same words. That
/// file has the old format because Xcode takes a catalog only from iOS 17 on.
@available(iOS 16.0, *)
struct SubmersionShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ShowLastDiveIntent(),
      phrases: [
        "Show my last dive in \(.applicationName)",
        "Open my last dive in \(.applicationName)",
      ],
      shortTitle: "Show my last dive",
      systemImageName: "water.waves")
    AppShortcut(
      intent: LastDiveIntent(),
      phrases: [
        "When did I last dive in \(.applicationName)",
        "What was my last dive in \(.applicationName)",
      ],
      shortTitle: "When did I last dive",
      systemImageName: "clock")
    AppShortcut(
      intent: DivesThisYearIntent(),
      phrases: [
        "How many dives this year in \(.applicationName)",
        "How many dives have I logged this year in \(.applicationName)",
      ],
      shortTitle: "How many dives this year",
      systemImageName: "number")
  }
}
