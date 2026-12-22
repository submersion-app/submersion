import 'package:flutter_map/flutter_map.dart' show LatLngBounds;

import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';

/// Saves a downloaded map region's depth for offline use and lets it go
/// with the region (issue #5356).
class RegionDepthStore {
  RegionDepthStore({required this.repository, required this.pins});

  final BathymetryRepository repository;
  final BathymetryRegionPinStore pins;

  /// Fetches the depth squares under [region] (the central
  /// [kRegionDepthMaxSquares] of a larger one), [kDepthMaxInFlight] at a
  /// time, pinned to [regionId] as they are fetched. Stops between
  /// batches once [isCancelled] says so. Reports through [onProgress] how
  /// many squares are done (fetched, or answered with no water) out of how
  /// many, before the first batch and after each one. Returns how many
  /// squares arrived.
  Future<int> downloadRegion(
    String regionId,
    LatLngBounds region, {
    bool Function()? isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final squares = depthSquaresForRegion(region);
    onProgress?.call(0, squares.length);
    var pinned = 0;
    for (var i = 0; i < squares.length; i += kDepthMaxInFlight) {
      if (isCancelled?.call() ?? false) break;
      final points = [
        for (final square in squares.skip(i).take(kDepthMaxInFlight))
          BathymetryRepository.cellPoint(square.cell),
      ];
      // Pinned before the fetch: each fetch's write runs the cache's byte
      // budget, which would otherwise evict this region's squares before
      // they were pinned. A pin whose fetch finds no water or fails holds
      // no row and costs nothing.
      // The same keys for the pin and the fetch: the lake pack's coverage
      // can arrive while the pin is written, and would key the fetch apart.
      final keys = [
        for (final point in points) BathymetryRepository.keyFor(point),
      ];
      await pins.pin(regionId, keys);
      final grids = await Future.wait([
        for (var j = 0; j < points.length; j++)
          repository.getGrid(points[j], key: keys[j]),
      ]);
      pinned += grids.nonNulls.length;
      onProgress?.call(i + points.length, squares.length);
    }
    return pinned;
  }

  /// Lets go of [regionId]'s depth (see [BathymetryRegionPinStore]).
  Future<void> releaseRegion(String regionId) => pins.releaseRegion(regionId);

  /// Lets go of the depth of every region not in [keep].
  Future<void> releaseRegionsExcept(Set<String> keep) =>
      pins.releaseRegionsExcept(keep);
}
