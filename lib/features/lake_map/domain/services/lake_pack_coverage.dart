import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

/// The lake pack coverage this device knows (issue #1511): the manifest and
/// outlines read last, from the copy kept on the device or from the network.
///
/// Process-wide on purpose, like the Swiss lake table: whether a point lies
/// in a pack lake decides its bathymetry cache key
/// (`BathymetryRepository.keyFor`, a static every terrain view calls), and
/// that has to be answered at once, never after a download. Only the
/// coverage notifier (`lakeLocatorProvider`) sets it; a test that sets it
/// puts the previous value back.
abstract final class LakePackCoverage {
  /// The known coverage, or null before any was read.
  static LakeLocator? locator;

  /// The pack water [point] lies in or next to; null without coverage.
  static LakeWater? waterAt(GeoPoint point) => locator?.waterAt(point);

  /// The pack water that crosses most of the square [halfSpanMeters] around
  /// [center]; null without coverage (see [LakeLocator.waterNear]).
  static LakeWater? waterNear(GeoPoint center, double halfSpanMeters) =>
      locator?.waterNear(center, halfSpanMeters);

  /// The water a request around [center] reads; null without coverage
  /// (see [LakeLocator.waterFor]).
  static LakeWater? waterFor(GeoPoint center, double halfSpanMeters) =>
      locator?.waterFor(center, halfSpanMeters);

  /// What a grid of [water] depends on besides the place: the archive (the
  /// start of its SHA-256) and the reference level depths are measured from.
  /// A new value means the cached grids of the water are out of date, so it
  /// is part of the grid source id and of the cache key.
  static String revisionOf(LakeWater water) =>
      '${water.asset.sha256.substring(0, 12)}-${water.waterLevelM}';

  /// The caption of the pack source [sourceId] (its survey and licence
  /// holder), or null while no coverage names it.
  static String? captionOf(String sourceId) {
    final source = locator?.manifest.sourceById(sourceId);
    return source == null ? null : captionFor(source);
  }

  /// [source] as a caption names it.
  static String captionFor(LakeSource source) =>
      '${source.name} (${source.attribution})';

  /// The sources of a lake pack grid, from its id
  /// `lakepack:<origin source id>:<water id>:<revision>`, for the source sheet
  /// a caption opens (issue #6003): the origin source first, as the caption
  /// names it, then the water's other sources (its shore ring) when the
  /// coverage still builds the water from that origin. Empty for any other
  /// grid, while no coverage is known, and for a source it does not name.
  static List<LakeSource> sourcesOfGrid(String gridId) {
    final parts = gridId.split(':');
    final manifest = locator?.manifest;
    if (manifest == null || parts.length < 2 || parts.first != 'lakepack') {
      return const [];
    }
    final origin = parts[1];
    final water = parts.length > 2 ? manifest.waterById(parts[2]) : null;
    final ids = {
      origin,
      if (water != null && water.sourceId == origin) ?water.shoreSourceId,
    };
    return [for (final id in ids) ?manifest.sourceById(id)];
  }

  /// The water of a lake pack grid read from another archive than the
  /// published one (an outdated offline copy of the lake), whose own entry
  /// then has its credit; null for any other grid.
  static String? waterOfOtherArchive(String gridId) {
    final parts = gridId.split(':');
    if (parts.length < 4 || parts.first != 'lakepack') return null;
    final archive = _archive.firstMatch(parts[3])?[1];
    final published = locator?.manifest.waterById(parts[2]);
    return archive == null || archive == published?.asset.revision
        ? null
        : parts[2];
  }

  /// [sourcesOfGrid] from the entry kept with an offline [copy], when the
  /// grid was read from that copy; else empty.
  static List<LakeSource> sourcesOfCopyGrid(
    String gridId,
    LakePackManifest copy,
  ) {
    final parts = gridId.split(':');
    final water = copy.waters.single;
    if (parts.length < 4 ||
        parts.first != 'lakepack' ||
        parts[1] != water.sourceId ||
        parts[2] != water.id ||
        _archive.firstMatch(parts[3])?[1] != water.asset.revision) {
      return const [];
    }
    return [
      for (final id in {water.sourceId, ?water.shoreSourceId})
        ?copy.sourceById(id),
    ];
  }

  /// The archive in a grid id's revision, before the water level.
  static final _archive = RegExp('^([0-9a-f]{12})-');
}
