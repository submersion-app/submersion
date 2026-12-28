import 'dart:convert';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/ssi_site_reference.dart';

/// Reading a dive site from its page on SSI's locator (issue #5659).
///
/// The locator has no API. Each site's page carries a schema.org `Place` as
/// JSON-LD, written for search engines, and that block is all this reads:
/// the visible page can be redesigned without the block changing. Only the
/// name, the position and the page's own address are taken; the description
/// and the photo are SSI's and stay there.

final _scriptOpen = RegExp(r'<script\b', caseSensitive: false);
final _scriptClose = RegExp(r'</script\s*>', caseSensitive: false);

/// A script tag's own text saying that it holds JSON-LD, quoted or not.
final _jsonLdType = RegExp(
  r'''\btype\s*=\s*(?:["']application/ld\+json["']|application/ld\+json(?=\s|$))''',
  caseSensitive: false,
);

/// What each JSON-LD script of [html] holds, in the page's order.
///
/// One pass from the top: each script is taken from its opening tag to its
/// closing one, as a browser takes it, so the text of a script is never
/// read as tags. The page is another party's, and may be 4 MB: looking on
/// to the end of it again from every tag (as one pattern over the whole
/// page does when tags never close) would hold the app for minutes. A
/// script with no end is where the page stops being read, since no later
/// one can have an end either.
Iterable<String> _blocksOf(String html) sync* {
  var from = 0;
  while (true) {
    final open = _scriptOpen.allMatches(html, from).firstOrNull;
    if (open == null) return;
    final tagEnd = html.indexOf('>', open.end);
    if (tagEnd < 0) return;
    final close = _scriptClose.allMatches(html, tagEnd + 1).firstOrNull;
    if (close == null) return;
    if (_jsonLdType.hasMatch(html.substring(open.end, tagEnd))) {
      yield html.substring(tagEnd + 1, close.start);
    }
    from = close.end;
  }
}

final _entity = RegExp(r'&(#[xX][0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z]+);');
final _whitespace = RegExp(r'\s+');

/// Longer than any dive site's name. The page is another party's text, and
/// a name is drawn in every list row and title it reaches.
const _maxNameLength = 200;

const _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// The site [html] describes, or null when it holds no place that can be
/// read as site [id]: no block, a block about another site, or a place with
/// neither a name nor a position.
SsiDiveSite? readSsiSitePage(String html, {required String id}) {
  // A place that names no address is the page's own only when no place
  // names the site: a dive center or a nearby place may be listed first.
  SsiDiveSite? unaddressed;
  // And never on a page that says it is another site's: what such a page
  // lists beside that site (a marina, a dive center) is not the site that
  // was asked for, and would be saved under its number.
  var isAnotherSites = false;
  for (final block in _blocksOf(html)) {
    final Object? json;
    try {
      json = jsonDecode(block.trim());
    } on FormatException {
      continue;
    }
    for (final candidate in _candidatesOf(json)) {
      if (_isAnotherSite(candidate, id)) {
        isAnotherSites = true;
        continue;
      }
      final read = _siteOf(candidate, id);
      if (read == null) continue;
      if (read.addressed) return read.site;
      unaddressed ??= read.site;
    }
  }
  return isAnotherSites ? null : unaddressed;
}

/// How deep lists and graphs are followed: a list of graphs of lists is
/// already more than any page writes, and the page is another party's.
const _maxDepth = 4;

/// The objects a block may hold its place as: itself, the items of a list,
/// and what its graph holds, each read the same way. A place nested inside
/// another (the destination a site is in) is not one of them.
Iterable<Map<String, Object?>> _candidatesOf(
  Object? json, [
  int depth = 0,
]) sync* {
  if (depth > _maxDepth) return;
  if (json is List) {
    for (final item in json) {
      yield* _candidatesOf(item, depth + 1);
    }
  } else if (json is Map<String, Object?>) {
    yield json;
    yield* _candidatesOf(json['@graph'], depth + 1);
  }
}

/// [place] read as site [id], and whether it names that site by its address
/// on the locator.
({SsiDiveSite site, bool addressed})? _siteOf(
  Map<String, Object?> place,
  String id,
) {
  if (!_isPlace(place['@type'])) return null;
  final url = _ssiAddress(place['url']);
  final about = _aboutOf(place);
  // A page that answers for another site, or for a destination, is not the
  // site that was asked for.
  if (about != null && ssiSiteIdOf(about.toString()) != id) return null;
  final name = _nameOf(place['name']);
  final location = _locationOf(place['geo']);
  if (name == null && location == null) return null;
  return (
    site: SsiDiveSite(
      id: id,
      name: name,
      location: location,
      // The page alone, on the locator itself: a query, a port or user
      // info in the page's own address is no part of a site's website.
      pageUrl: url == null
          ? ssiSitePageUrl(id)
          : Uri(scheme: 'https', host: 'www.scubago.com', path: url.path),
    ),
    addressed: about != null,
  );
}

/// The address on the locator that [place] says it is: its `url`, or else
/// its `@id`.
Uri? _aboutOf(Map<String, Object?> place) =>
    _ssiAddress(place['url']) ?? _ssiAddress(place['@id']);

/// Whether [place] is, by its address on the locator, a dive site other
/// than [id]. A destination is not one: a site lies in its destination.
bool _isAnotherSite(Map<String, Object?> place, String id) {
  if (!_isPlace(place['@type'])) return false;
  final about = _aboutOf(place);
  if (about == null) return false;
  final named = ssiSiteIdOf(about.toString());
  return named != null && named != id;
}

bool _isPlace(Object? type) => switch (type) {
  final String one => one == 'Place',
  final List many => many.contains('Place'),
  _ => false,
};

/// [value] as an address on the locator, or null when it is not one.
Uri? _ssiAddress(Object? value) {
  if (value is! String) return null;
  final url = Uri.tryParse(value.trim());
  return url != null && isSsiHost(url) ? url : null;
}

String? _nameOf(Object? value) {
  if (value is! String) return null;
  final decoded = value.replaceAllMapped(
    _entity,
    (match) => _decoded(match) ?? match[0]!,
  );
  // By code point, so a character outside the basic plane is never halved.
  final name = String.fromCharCodes(
    decoded.runes.where(_isDrawable),
  ).replaceAll(_whitespace, ' ').trim();
  if (name.isEmpty) return null;
  final runes = name.runes;
  if (runes.length <= _maxNameLength) return name;
  return String.fromCharCodes(runes.take(_maxNameLength)).trimRight();
}

/// Whether [rune] can stand in a name. Half of a surrogate pair cannot:
/// text that holds one is not laid out at all, wherever it is shown. A
/// control character draws nothing; the ones that are white space are kept,
/// to be read as a space.
bool _isDrawable(int rune) {
  if (rune >= 0xD800 && rune <= 0xDFFF) return false;
  final isControl = rune < 0x20 || (rune >= 0x7F && rune <= 0x9F);
  return !isControl || (rune >= 0x09 && rune <= 0x0D);
}

/// The character an HTML entity stands for, or null to leave it as written.
String? _decoded(Match entity) {
  final body = entity[1]!;
  if (!body.startsWith('#')) return _namedEntities[body.toLowerCase()];
  final hex = body[1] == 'x' || body[1] == 'X';
  final code = int.tryParse(body.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
  if (code == null || code <= 0 || code > 0x10FFFF) return null;
  // Half of a surrogate pair is no character.
  if (code >= 0xD800 && code <= 0xDFFF) return null;
  return String.fromCharCode(code);
}

GeoPoint? _locationOf(Object? geo) {
  if (geo is! Map<String, Object?>) return null;
  final latitude = _numberOf(geo['latitude']);
  final longitude = _numberOf(geo['longitude']);
  if (latitude == null || longitude == null) return null;
  if (latitude < -90 || latitude > 90) return null;
  if (longitude < -180 || longitude > 180) return null;
  // What a locator writes for a site whose position it does not know.
  if (latitude == 0 && longitude == 0) return null;
  return GeoPoint(latitude, longitude);
}

double? _numberOf(Object? value) {
  final number = switch (value) {
    final num n => n.toDouble(),
    final String text => double.tryParse(text.trim()),
    _ => null,
  };
  return number != null && number.isFinite ? number : null;
}
