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

/// [digits] as the locator writes a site's number: 0107845 and 107845 are
/// one site, and a page names it the second way.
String _number(String digits) => digits.replaceFirst(_leadingZeros, '');

/// Whether [url] is on SSI's locator, over https.
bool isSsiHost(Uri url) =>
    url.isScheme('https') && _hosts.contains(url.host.toLowerCase());

/// The number of the SSI dive site [text] names: digits alone, or a link to
/// the site's page on the locator, with or without its scheme (a link
/// copied from a message often has none). Null for anything else.
String? ssiSiteIdOf(String text) {
  final trimmed = text.trim();
  if (_digitsOnly.hasMatch(trimmed)) return _number(trimmed);
  // A scheme is one only at the start: a link may carry another address in
  // its query.
  final url = Uri.tryParse(
    _scheme.hasMatch(trimmed) ? trimmed : 'https://$trimmed',
  );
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
