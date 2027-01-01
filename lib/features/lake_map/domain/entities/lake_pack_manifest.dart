import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/core/utils/off_isolate.dart';

/// Why a lake pack manifest could not be used.
enum LakePackManifestFailure {
  /// Not the shape this build expects.
  malformed,

  /// A schema this build does not know; a newer app is needed.
  unsupportedFormat,
}

class LakePackManifestException implements Exception {
  const LakePackManifestException(this.reason, [this.detail]);

  final LakePackManifestFailure reason;
  final String? detail;

  @override
  String toString() =>
      'LakePackManifestException(${reason.name}${detail == null ? '' : ': $detail'})';
}

/// WGS84 extent of a water body's lake-bed data.
class LakeBbox extends Equatable {
  const LakeBbox({
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  final double west;
  final double south;
  final double east;
  final double north;

  /// Whether the point lies inside, widened by [marginDegrees] on every side
  /// (or by [marginLonDegrees] east and west, when given: a degree of
  /// longitude shrinks with the latitude).
  bool contains(
    double latitude,
    double longitude, {
    double marginDegrees = 0,
    double? marginLonDegrees,
  }) {
    final lonMargin = marginLonDegrees ?? marginDegrees;
    return latitude >= south - marginDegrees &&
        latitude <= north + marginDegrees &&
        longitude >= west - lonMargin &&
        longitude <= east + lonMargin;
  }

  LakeBbox copyWith({
    double? west,
    double? south,
    double? east,
    double? north,
  }) => LakeBbox(
    west: west ?? this.west,
    south: south ?? this.south,
    east: east ?? this.east,
    north: north ?? this.north,
  );

  @override
  List<Object?> get props => [west, south, east, north];
}

/// A file of the pack: where it is published and how to verify it.
class LakePackAsset extends Equatable {
  const LakePackAsset({
    required this.url,
    required this.size,
    required this.sha256,
  });

  final Uri url;
  final int size;

  /// Lower-case hex; changes whenever the file changes.
  final String sha256;

  /// The start of [sha256]: names this revision of the file in cache
  /// paths, offline copies and bathymetry grid ids.
  String get revision => sha256.substring(0, 12);

  LakePackAsset copyWith({Uri? url, int? size, String? sha256}) =>
      LakePackAsset(
        url: url ?? this.url,
        size: size ?? this.size,
        sha256: sha256 ?? this.sha256,
      );

  @override
  List<Object?> get props => [url, size, sha256];
}

/// A data source a water body was built from; its attribution must be shown
/// wherever its data is.
class LakeSource extends Equatable {
  const LakeSource({
    required this.id,
    required this.name,
    required this.attribution,
    required this.license,
    required this.url,
    this.licenseUrl,
  });

  final String id;
  final String name;
  final String attribution;
  final String license;
  final Uri url;

  /// The link to the licence text, when the pack names one (`licenseUrl`).
  /// Older packs carry the link inside [license] instead.
  final Uri? licenseUrl;

  LakeSource copyWith({
    String? id,
    String? name,
    String? attribution,
    String? license,
    Uri? url,
    Uri? licenseUrl,
  }) => LakeSource(
    id: id ?? this.id,
    name: name ?? this.name,
    attribution: attribution ?? this.attribution,
    license: license ?? this.license,
    url: url ?? this.url,
    licenseUrl: licenseUrl ?? this.licenseUrl,
  );

  @override
  List<Object?> get props => [id, name, attribution, license, url, licenseUrl];
}

/// One water body of the pack: a PMTiles archive of Terrarium-encoded
/// elevation tiles (lake bed, optionally a shore ring), with the fixed
/// reference level depths are measured from.
class LakeWater extends Equatable {
  const LakeWater({
    required this.id,
    required this.name,
    required this.country,
    required this.sourceId,
    required this.bbox,
    required this.waterLevelM,
    required this.minZoom,
    required this.maxZoom,
    required this.asset,
    this.otherCountries = const [],
    this.shoreSourceId,
    this.sourceDatetime,
  });

  /// `<country>-<name>`, lower case, stable across releases.
  final String id;
  final String name;

  /// ISO 3166-1 alpha-2, upper case.
  final String country;

  /// The further countries a border lake lies in, in the release's order,
  /// without [country] and without repeats. Empty for most lakes, and for
  /// all of them in a release that does not list them.
  final List<String> otherCountries;

  /// Every country the lake lies in, [country] first.
  List<String> get countries => [country, ...otherCountries];

  final String sourceId;
  final String? shoreSourceId;
  final LakeBbox bbox;

  /// Metres above sea level; depth = [waterLevelM] - elevation.
  final double waterLevelM;
  final String? sourceDatetime;
  final int minZoom;
  final int maxZoom;
  final LakePackAsset asset;

  LakeWater copyWith({
    String? id,
    String? name,
    String? country,
    List<String>? otherCountries,
    String? sourceId,
    String? shoreSourceId,
    LakeBbox? bbox,
    double? waterLevelM,
    String? sourceDatetime,
    int? minZoom,
    int? maxZoom,
    LakePackAsset? asset,
  }) => LakeWater(
    id: id ?? this.id,
    name: name ?? this.name,
    country: country ?? this.country,
    otherCountries: otherCountries ?? this.otherCountries,
    sourceId: sourceId ?? this.sourceId,
    shoreSourceId: shoreSourceId ?? this.shoreSourceId,
    bbox: bbox ?? this.bbox,
    waterLevelM: waterLevelM ?? this.waterLevelM,
    sourceDatetime: sourceDatetime ?? this.sourceDatetime,
    minZoom: minZoom ?? this.minZoom,
    maxZoom: maxZoom ?? this.maxZoom,
    asset: asset ?? this.asset,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    country,
    otherCountries,
    sourceId,
    shoreSourceId,
    bbox,
    waterLevelM,
    sourceDatetime,
    minZoom,
    maxZoom,
    asset,
  ];
}

/// The lake pack's `manifest.json` (issue #1511): every water body of a
/// release, its sources and, optionally, the file with the lake outlines.
/// Format: docs/format.md in submersion-app/submersion-bathymetry-pack.
class LakePackManifest extends Equatable {
  LakePackManifest({
    required this.schemaVersion,
    required this.release,
    required this.prototype,
    required List<LakeSource> sources,
    required List<LakeWater> waters,
    this.outlines,
  }) : sources = List.unmodifiable(sources),
       waters = List.unmodifiable(waters);

  static const supportedSchemaVersions = {0};

  final int schemaVersion;
  final String release;

  /// A release whose format and URLs may still change.
  final bool prototype;
  final List<LakeSource> sources;
  final List<LakeWater> waters;

  /// GeoJSON outlines of every water body; absent in older releases.
  final LakePackAsset? outlines;

  LakeSource? sourceById(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Built on first use and kept: a manifest lists thousands of waters, and
  /// the lake locator asks once per outline (issue #6033). With a duplicate
  /// id (which [parse] rejects) the first water wins, as a scan would.
  late final Map<String, LakeWater> _watersById = () {
    final byId = <String, LakeWater>{};
    for (final w in waters) {
      byId.putIfAbsent(w.id, () => w);
    }
    return byId;
  }();

  LakeWater? waterById(String id) => _watersById[id];

  LakePackManifest copyWith({
    int? schemaVersion,
    String? release,
    bool? prototype,
    List<LakeSource>? sources,
    List<LakeWater>? waters,
    LakePackAsset? outlines,
  }) => LakePackManifest(
    schemaVersion: schemaVersion ?? this.schemaVersion,
    release: release ?? this.release,
    prototype: prototype ?? this.prototype,
    sources: sources ?? this.sources,
    waters: waters ?? this.waters,
    outlines: outlines ?? this.outlines,
  );

  @override
  List<Object?> get props => [
    schemaVersion,
    release,
    prototype,
    sources,
    waters,
    outlines,
  ];

  /// [parse] on a background isolate once [source] is large enough to stall
  /// the UI (a release manifest is over a megabyte; issue #6032), inline
  /// below that and on the web. A [LakePackManifestException] reaches the
  /// caller as [parse] throws it.
  static Future<LakePackManifest> parseOffIsolate(
    String source, {
    bool allowLoopbackHttp = false,
    OffIsolateRunner runner = isolateRun,
  }) => runOffIsolate(
    () => parse(source, allowLoopbackHttp: allowLoopbackHttp),
    bytes: source.length,
    isExpected: (e) => e is LakePackManifestException,
    runner: runner,
  );

  /// Throws [LakePackManifestException] when [source] is not a manifest
  /// this build can use.
  ///
  /// Assets must be served over https. With [allowLoopbackHttp], which only
  /// debug builds pass, an asset may also come over plain http from this
  /// device (127.0.0.1 or localhost), so a locally built pack can be tested
  /// with the pipeline's test server before it is published.
  static LakePackManifest parse(
    String source, {
    bool allowLoopbackHttp = false,
  }) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException catch (e) {
      throw LakePackManifestException(
        LakePackManifestFailure.malformed,
        e.message,
      );
    }
    final root = _map(json, 'manifest');
    final schema = _int(root, 'schemaVersion');
    if (!supportedSchemaVersions.contains(schema)) {
      throw LakePackManifestException(
        LakePackManifestFailure.unsupportedFormat,
        'schema $schema',
      );
    }
    final sources = [
      for (final s in _list(root, 'sources')) _source(_map(s, 'source')),
    ];
    final sourceIds = <String>{};
    for (final s in sources) {
      if (!sourceIds.add(s.id)) _malformed('duplicate source ${s.id}');
    }
    final waters = <LakeWater>[];
    final ids = <String>{};
    for (final entry in _list(root, 'waters')) {
      final water = _water(_map(entry, 'water'), sourceIds, allowLoopbackHttp);
      if (!ids.add(water.id)) _malformed('duplicate water ${water.id}');
      waters.add(water);
    }
    return LakePackManifest(
      schemaVersion: schema,
      release: _string(root, 'release'),
      prototype: root['prototype'] == true,
      sources: sources,
      waters: waters,
      outlines: root['outlines'] == null
          ? null
          : _asset(_map(root['outlines'], 'outlines'), allowLoopbackHttp),
    );
  }
}

final _idPattern = RegExp(r'^[a-z]{2}-[a-z0-9-]+$');
final _countryPattern = RegExp(r'^[A-Z]{2}$');
final _shaPattern = RegExp(r'^[0-9a-f]{64}$');

/// Source ids end up in grid ids
/// (`lakepack:<source>:<water>:<revision>`), which are split on ':',
/// so they hold no ':' (nor anything but plain lower-case words).
final _sourceIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]*$');

Never _malformed(String detail) =>
    throw LakePackManifestException(LakePackManifestFailure.malformed, detail);

Map<String, Object?> _map(Object? value, String what) {
  if (value is Map<String, Object?>) return value;
  _malformed('$what is not an object');
}

List<Object?> _list(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is List<Object?>) return value;
  _malformed('$key is not a list');
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  _malformed('$key is not a string');
}

int _int(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  _malformed('$key is not an integer');
}

double _double(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is num && value.isFinite) return value.toDouble();
  _malformed('$key is not a number');
}

Uri _httpsUrl(
  Map<String, Object?> json,
  String key, {
  bool allowLoopbackHttp = false,
}) {
  final url = Uri.tryParse(_string(json, key));
  final loopbackHttp =
      allowLoopbackHttp &&
      url != null &&
      url.scheme == 'http' &&
      (url.host == '127.0.0.1' || url.host == 'localhost');
  if (url == null ||
      (url.scheme != 'https' && !loopbackHttp) ||
      url.host.isEmpty) {
    _malformed('$key is not an https URL');
  }
  return url;
}

LakePackAsset _asset(Map<String, Object?> json, bool allowLoopbackHttp) {
  final size = _int(json, 'size');
  final sha = _string(json, 'sha256');
  if (size <= 0) _malformed('asset size $size');
  if (!_shaPattern.hasMatch(sha)) _malformed('asset sha256 $sha');
  return LakePackAsset(
    url: _httpsUrl(json, 'url', allowLoopbackHttp: allowLoopbackHttp),
    size: size,
    sha256: sha,
  );
}

LakeSource _source(Map<String, Object?> json) {
  final id = _string(json, 'id');
  if (!_sourceIdPattern.hasMatch(id)) _malformed('source id $id');
  return LakeSource(
    id: id,
    name: _string(json, 'name'),
    attribution: _string(json, 'attribution'),
    license: _string(json, 'license'),
    url: _httpsUrl(json, 'url'),
    licenseUrl: _optionalHttpsUrl(json, 'licenseUrl'),
  );
}

/// A link that only adds to what the pack says: when it is missing or no
/// https link, it is left out and the pack stays usable.
Uri? _optionalHttpsUrl(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) return null;
  final uri = Uri.tryParse(value);
  return uri != null && uri.isScheme('https') && uri.host.isNotEmpty
      ? uri
      : null;
}

LakeBbox _bbox(Map<String, Object?> json) {
  final value = json['bbox'];
  if (value is! List<Object?> ||
      value.length != 4 ||
      value.any((v) => v is! num || !v.isFinite)) {
    _malformed('bbox is not four numbers');
  }
  final [w, s, e, n] = [for (final v in value) (v! as num).toDouble()];
  if (w < -180 || e > 180 || s < -90 || n > 90 || w >= e || s >= n) {
    _malformed('bbox $value');
  }
  return LakeBbox(west: w, south: s, east: e, north: n);
}

String _countryCode(Object? value) {
  if (value is String && _countryPattern.hasMatch(value)) return value;
  _malformed('country $value');
}

/// The optional `countries` of a water besides [country]. Whether the list
/// repeats [country] or not reads the same.
List<String> _otherCountries(Map<String, Object?> json, String country) {
  if (json['countries'] == null) return const [];
  final codes = {
    for (final code in _list(json, 'countries')) _countryCode(code),
  };
  return List.unmodifiable(codes.where((code) => code != country));
}

LakeWater _water(
  Map<String, Object?> json,
  Set<String> sourceIds,
  bool allowLoopbackHttp,
) {
  final id = _string(json, 'id');
  if (!_idPattern.hasMatch(id)) _malformed('water id $id');
  final country = _countryCode(json['country']);
  final sourceId = _string(json, 'sourceId');
  if (!sourceIds.contains(sourceId)) _malformed('unknown source $sourceId');
  final shore = json['shoreSourceId'];
  if (shore != null && (shore is! String || !sourceIds.contains(shore))) {
    _malformed('unknown shore source $shore');
  }
  final minZoom = _int(json, 'minZoom');
  final maxZoom = _int(json, 'maxZoom');
  if (minZoom < 0 || maxZoom > 24 || minZoom > maxZoom) {
    _malformed('zoom $minZoom..$maxZoom');
  }
  final datetime = json['sourceDatetime'];
  return LakeWater(
    id: id,
    name: _string(json, 'name'),
    country: country,
    otherCountries: _otherCountries(json, country),
    sourceId: sourceId,
    shoreSourceId: shore as String?,
    bbox: _bbox(json),
    waterLevelM: _double(json, 'waterLevelM'),
    sourceDatetime: datetime is String && datetime.isNotEmpty ? datetime : null,
    minZoom: minZoom,
    maxZoom: maxZoom,
    asset: _asset(_map(json['asset'], 'asset'), allowLoopbackHttp),
  );
}
