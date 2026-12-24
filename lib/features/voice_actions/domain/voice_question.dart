/// A question a voice assistant can ask about the logbook.
///
/// [wireName] is what the Swift and Kotlin code sends, so it never changes.
enum VoiceQuestion {
  lastDive('last_dive'),
  divesThisYear('dives_this_year');

  const VoiceQuestion(this.wireName);

  final String wireName;

  /// The question called [name], or null when there is none.
  static VoiceQuestion? fromWireName(String? name) {
    for (final question in values) {
      if (question.wireName == name) return question;
    }
    return null;
  }
}
