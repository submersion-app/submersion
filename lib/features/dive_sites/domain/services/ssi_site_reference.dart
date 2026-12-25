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

/// Whether [url] is on SSI's locator, over https.
bool isSsiHost(Uri url) =>
    url.isScheme('https') && _hosts.contains(url.host.toLowerCase());

/// The number of the SSI dive site [text] names: digits alone, or a link to
/// the site's page on the locator. Null for anything else.
String? ssiSiteIdOf(String text) {
  final trimmed = text.trim();
  if (_digitsOnly.hasMatch(trimmed)) return trimmed;
  final url = Uri.tryParse(trimmed);
  if (url == null || !(url.isScheme('https') || url.isScheme('http'))) {
    return null;
  }
  if (!_hosts.contains(url.host.toLowerCase())) return null;
  final segments = [
    for (final segment in url.pathSegments)
      if (segment.isNotEmpty) segment,
  ];
  final at = segments.indexOf('explore');
  // The site is the segment after `explore/divesite`, and the last one.
  if (at < 0 || segments.length != at + 3 || segments[at + 1] != 'divesite') {
    return null;
  }
  final digits = _trailingDigits.firstMatch(segments[at + 2])?.group(1);
  if (digits == null || digits.length > _maxDigits) return null;
  return digits;
}

/// The page of site [id] on the locator. English, whatever the diver's
/// language: only the name and the position are read from it.
Uri ssiSitePageUrl(String id) =>
    Uri.https('www.scubago.com', '/en/explore/divesite/$id');
