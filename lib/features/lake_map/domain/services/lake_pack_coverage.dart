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
    return source == null ? null : '${source.name} (${source.attribution})';
  }
}
