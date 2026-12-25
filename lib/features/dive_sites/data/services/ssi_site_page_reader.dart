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

final _block = RegExp(
  r'''<script\b[^>]*\btype\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script\s*>''',
  caseSensitive: false,
  dotAll: true,
);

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
  for (final match in _block.allMatches(html)) {
    final Object? json;
    try {
      json = jsonDecode(match.group(1)!.trim());
    } on FormatException {
      continue;
    }
    for (final candidate in _candidatesOf(json)) {
      final read = _siteOf(candidate, id);
      if (read == null) continue;
      if (read.addressed) return read.site;
      unaddressed ??= read.site;
    }
  }
  return unaddressed;
}

/// The objects a block may hold its place as: itself, the items of a list,
/// and the items of a graph. A place nested inside another (the destination
/// a site is in) is not one of them.
Iterable<Map<String, Object?>> _candidatesOf(Object? json) sync* {
  if (json is List) {
    yield* json.whereType<Map<String, Object?>>();
  } else if (json is Map<String, Object?>) {
    yield json;
    if (json['@graph'] case final List graph) {
      yield* graph.whereType<Map<String, Object?>>();
    }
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
  final about = url ?? _ssiAddress(place['@id']);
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
      pageUrl: url ?? ssiSitePageUrl(id),
    ),
    addressed: about != null,
  );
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
  final name = value
      .replaceAllMapped(_entity, (match) => _decoded(match) ?? match[0]!)
      .replaceAll(_whitespace, ' ')
      .trim();
  if (name.isEmpty) return null;
  final runes = name.runes;
  if (runes.length <= _maxNameLength) return name;
  // By code point, so a character outside the basic plane is never halved.
  return String.fromCharCodes(runes.take(_maxNameLength)).trimRight();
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
