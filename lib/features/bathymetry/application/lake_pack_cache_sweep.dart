import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

/// The preference holding the key of the last lake pack manifest whose
/// claimed cells were swept (see [LakePackSource.claimSweepKey]).
const lakePackSweptPreference = 'bathymetry_lake_pack_swept';

/// Drops the cached bathymetry rows a lake pack manifest outdates (issue
/// #1511). Called for every manifest the lake pack source decides with.
///
/// Rows of lake revisions no longer published go every time: that only
/// touches the pack's own rows. The cells another source answered inside the
/// pack's lakes go once per manifest, remembered in [preferences]: a cell
/// the pack then declines (mostly land, no tiles in a detail patch) is
/// answered by another source again, and deleting it at every start would
/// fetch it again each launch, or lose it when that start is offline.
/// Without [preferences] the sweep runs every time.
Future<void> clearRowsOutdatedByLakePack(
  BathymetryRepository repository,
  LakeLocator locator, {
  SharedPreferences? preferences,
}) async {
  await repository.clearStaleLakePackRows(
    LakePackSource.gridSourceIds(locator.manifest),
  );
  final sweep = LakePackSource.claimSweepKey(locator.manifest);
  if (preferences?.getString(lakePackSweptPreference) == sweep) return;
  await repository.clearRowsClaimedBy(
    (center) => LakePackSource.waterFor(locator, center) != null,
    exceptSourcePrefix: LakePackSource.gridSourcePrefix,
  );
  await preferences?.setString(lakePackSweptPreference, sweep);
}
