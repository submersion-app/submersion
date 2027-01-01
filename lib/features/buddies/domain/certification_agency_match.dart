/// Whether a buddy's certification [title] already names [agencyName], so a
/// certification line need not append the agency a second time.
///
/// A diver's own "Name on the card" spells the agency in its own casing and
/// spacing ("Padi Rescue Diver", "PADI - Rescue Diver"), so it is matched
/// loosely, ignoring everything but letters and digits.
///
/// A [derived] title is the app's own level name, which names an agency only
/// as a whole word. Matching it loosely would find acronyms inside ordinary
/// words ("Decompression" holds "ssi", "Reddingsduiker" holds "ddi") and drop
/// the agency from the line (issue #5743).
bool certificationTitleNamesAgency(
  String title,
  String agencyName, {
  required bool derived,
}) {
  if (derived) {
    final agency = _words(agencyName);
    return agency.isNotEmpty && ' ${_words(title)} '.contains(' $agency ');
  }
  final agency = _loose(agencyName);
  return agency.isNotEmpty && _loose(title).contains(agency);
}

final _wordPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

String _words(String s) =>
    _wordPattern.allMatches(s.toLowerCase()).map((m) => m[0]).join(' ');

String _loose(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
