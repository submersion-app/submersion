/// Naming a dive site on SSI's dive site locator, scubago.com (issue #5659).
///
/// A site there has a number, and a public page at
/// `/en/explore/divesite/<slug>-<number>` that also answers to the number
/// alone. The app only ever asks the address it builds from that number
/// ([ssiSitePageUrl]), never one a diver pasted.
library;

const _hosts = {'scubago.com', 'www.scubago.com'};

/// Longer than any site number, and short enough to stay a number.
const _maxDigits = 12;

final _digitsOnly = RegExp('^[0-9]{1,$_maxDigits}\$');
final _trailingDigits = RegExp(r'(?:^|[^0-9])([0-9]+)$');
final _leadingZeros = RegExp('^0+(?=[0-9])');
final _scheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://');
final _whitespace = RegExp(r'\s+');

/// What stands around a link in a sentence and is no part of it: brackets
/// and quotes before it, those and the sentence's own marks after it.
final _before = RegExp('^[(<\\[{"\'“‘«（「『【]+');
final _after = RegExp('[)>\\]}"\'”’»）」』】.,;:!?。、，！？：；]+\$');

/// Where the ten digits start in the scripts a number may be typed in
/// besides ASCII: Arabic-Indic, its eastern form, and full-width, as a
/// Japanese or Chinese input method writes them.
const _otherZeros = [0x0660, 0x06F0, 0xFF10];

/// [text] with the digits of those scripts as the ASCII ones they are.
String _asciiDigits(String text) => String.fromCharCodes([
  for (final unit in text.codeUnits) _asciiDigit(unit),
]);

int _asciiDigit(int unit) {
  for (final zero in _otherZeros) {
    if (unit >= zero && unit <= zero + 9) return 0x30 + unit - zero;
  }
  return unit;
}

/// [digits] as the locator writes a site's number: 0107845 and 107845 are
/// one site, and a page names it the second way.
String _number(String digits) => digits.replaceFirst(_leadingZeros, '');

/// Whether [url] is on SSI's locator, over https.
bool isSsiHost(Uri url) =>
    url.isScheme('https') && _hosts.contains(url.host.toLowerCase());

/// The number of the SSI dive site [text] names: digits alone, or a link to
/// the site's page on the locator, with or without its scheme (a link
/// copied from a message often has none). Null for anything else.
///
/// A link may come with the words it was copied with: the first word that
/// is one is read. A number is one only alone, since a number among words
/// ("3 dives at ...") is not the site's.
String? ssiSiteIdOf(String text) {
  final trimmed = text.trim();
  if (trimmed.length <= _maxDigits) {
    final digits = _asciiDigits(trimmed);
    if (_digitsOnly.hasMatch(digits)) return _number(digits);
  }
  for (final word in trimmed.split(_whitespace)) {
    final id = _idOfLink(
      word.replaceFirst(_before, '').replaceFirst(_after, ''),
    );
    if (id != null) return id;
  }
  return null;
}

/// The number of the site [link] is the page of, or null when it is not a
/// link to one.
String? _idOfLink(String link) {
  if (link.isEmpty) return null;
  // A scheme is one only at the start: a link may carry another address in
  // its query.
  final url = Uri.tryParse(_scheme.hasMatch(link) ? link : 'https://$link');
  if (url == null || !(url.isScheme('https') || url.isScheme('http'))) {
    return null;
  }
  if (!_hosts.contains(url.host.toLowerCase())) return null;
  final segments = ssiPathSegments(url);
  final at = segments.indexOf('explore');
  // The site is the segment after `explore/divesite`, and the last one.
  if (at < 0 || segments.length != at + 3 || segments[at + 1] != 'divesite') {
    return null;
  }
  final digits = _trailingDigits.firstMatch(segments[at + 2])?.group(1);
  if (digits == null || digits.length > _maxDigits) return null;
  return _number(digits);
}

/// The segments of [url]'s path as they are written, the empty ones left
/// out. Not `Uri.pathSegments`, which decodes each and throws on an escape
/// that is not UTF-8, as an older address writes an accented letter: what is
/// looked for here is plain ASCII either way.
List<String> ssiPathSegments(Uri url) => [
  for (final segment in url.path.split('/'))
    if (segment.isNotEmpty) segment,
];

/// The page of site [id] on the locator. English, whatever the diver's
/// language: only the name and the position are read from it.
Uri ssiSitePageUrl(String id) =>
    Uri.https('www.scubago.com', '/en/explore/divesite/$id');
