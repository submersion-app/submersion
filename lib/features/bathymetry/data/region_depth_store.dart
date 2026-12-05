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
  /// time, and pins every one that arrived to [regionId]. Stops between
  /// batches once [isCancelled] says so. Returns how many squares it pinned.
  Future<int> downloadRegion(
    String regionId,
    LatLngBounds region, {
    bool Function()? isCancelled,
  }) async {
    final squares = depthSquaresForRegion(region);
    final keys = <String>[];
    for (var i = 0; i < squares.length; i += kDepthMaxInFlight) {
      if (isCancelled?.call() ?? false) break;
      await Future.wait([
        for (final square in squares.skip(i).take(kDepthMaxInFlight))
          () async {
            final point = BathymetryRepository.cellPoint(square.cell);
            if (await repository.getGrid(point) != null) {
              keys.add(BathymetryRepository.keyFor(point));
            }
          }(),
      ]);
    }
    await pins.pin(regionId, keys);
    return keys.length;
  }

  /// Lets go of [regionId]'s depth (see [BathymetryRegionPinStore]).
  Future<void> releaseRegion(String regionId) => pins.releaseRegion(regionId);
}
