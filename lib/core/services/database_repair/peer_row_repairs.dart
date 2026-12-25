import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/combine_source_slot_stamp.dart';
import 'package:submersion/core/database/combined_dive_summary_repair.dart';
import 'package:submersion/core/database/computer_tissue_scalar_move.dart';
import 'package:submersion/core/database/cylinder_volume_repair.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';
import 'package:submersion/core/database/dive_water_temp_fill.dart';
import 'package:submersion/core/database/duplicate_primary_series_repair.dart';
import 'package:submersion/core/database/last_service_date_repair.dart';
import 'package:submersion/core/database/lone_download_source_repair.dart';
import 'package:submersion/core/database/site_derived_dive_values.dart';
import 'package:submersion/core/database/source_duration_repair.dart';
import 'package:submersion/core/database/starting_gas_switch_repair.dart';
import 'package:submersion/core/database/weather_fetched_at_repair.dart';
import 'package:submersion/core/services/change_log/unlogged_dive_start_time_repair.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/data/services/custom_species_twins.dart';
import 'package:submersion/features/trips/data/repositories/undated_trip_dive_repair.dart';

/// What [runPeerRowRepairs] did.
class PeerRowRepairResult {
  const PeerRowRepairResult({this.corrected = 0, this.failures = const []});

  /// Rows corrected, over all repairs.
  final int corrected;

  /// What each repair that failed threw. The others still ran.
  final List<Object> failures;
}

/// Runs the data rungs again over rows this database did not have when it ran
/// them: a sync's, just applied, or, for Repair database, all of them.
///
/// Each is one transaction, and one that fails does not stop the rest. Each
/// reads only rows still in the old shape, so it is a cheap no-op once
/// every peer is current, and each leaves the sync stamp alone, as its rung
/// does: the sending peer makes the same change when it upgrades. The two
/// that write what a peer cannot derive, dates for a trip and folded species,
/// mark their rows for sync through [sync]. A combined dive keeps its shape
/// once repaired, and a dive with no temperature on any source stays empty
/// once filled, so most read only [diveIds], the dives a payload touched;
/// null sweeps the whole library.
///
/// | A peer below | publishes |
/// | --- | --- |
/// | v318 | the CNS, OTU and deco model inside the tissue snapshot (issue #2555) |
/// | v337 | `weather_fetched_at` in milliseconds (issue #4119) |
/// | v340 | a combined dive with its first segment's summaries (issue #4136) |
/// | v346 | a last service date older than the newest record (issue #4201) |
/// | v349 | a downloaded dive with no water temperature (issue #4333) |
/// | v356 | a combined dive with no merge slots on its sources (issue #4367) |
/// | v368 | a cylinder volume in cubic feet as water volume (issue #4534) |
/// | v380 | a lone download with no primary row, and a live series duplicating its source's own (issue #4847) |
/// | v398 | a site's altitude and water type copied onto a dive (issue #5040) |
/// | v419 | a source whose duration is the bottom time (issue #5325) |
/// | v430 | a transmitter's label as its cylinder's name (issue #5353) |
/// | v436 | a file's starting gas as a switch at the first sample (issue #5582) |
/// | v443 | a filled plan or draft at the planned start (issue #5702) |
///
/// A peer on a catalog below the one bundled here also sends a custom species
/// the upgrade folded into a built-in row, and sightings of it (issue #5274).
///
/// Not repeated: the v398 fill of empty entry and exit methods, which would
/// put back a method the diver cleared on another device; and the v358 rating
/// scale (issue #4415), which the serializer applies as it writes each dive.
///
/// [switchDiveIds] are dives whose switches or cylinders arrived without
/// them; the starting switches of those are looked at too.
///
/// [clearTankLabels] clears the cylinder names an apply changed to a
/// transmitter's label. Only a sync can tell those from a name the diver
/// chose, so without it no name is touched.
///
/// [onRequest] is for a repair the diver asked for. Its start time
/// corrections stay in the change log, where they can be undone; a sync's do
/// not. And it leaves the altitude and water type of dives alone: the copies
/// of a site's values went when this library passed v398, and each sync
/// clears those it brings, so one still equal to its site's is the diver's.
Future<PeerRowRepairResult> runPeerRowRepairs(
  AppDatabase db,
  SyncRepository sync, {
  Iterable<String>? diveIds,
  Iterable<String>? switchDiveIds,
  Future<int> Function()? clearTankLabels,
  bool onRequest = false,
}) async {
  final repairs = <(String, List<TableInfo>, Future<int> Function())>[
    ('weather times', [db.dives], () => repairWeatherFetchedAtSeconds(db)),
    (
      'combined dive summaries',
      [db.dives],
      () => repairCombinedDiveSummaries(db, diveIds: diveIds),
    ),
    (
      'dive start times',
      [db.dives],
      () => onRequest
          ? repairDiveStartTimes(db, diveIds: diveIds)
          : repairDiveStartTimesUnlogged(db, diveIds: diveIds),
    ),
    (
      'tissue snapshots',
      [db.dives, db.diveDataSources],
      () => moveComputerTissueScalars(db),
    ),
    (
      'water temperatures',
      [db.dives],
      () => fillDiveWaterTempsFromSources(db, diveIds: diveIds),
    ),
    if (!onRequest)
      (
        'site values on dives',
        [db.dives],
        () => clearSiteCopiedDiveValues(db, diveIds: diveIds),
      ),
    (
      'merge slots',
      [db.diveDataSources],
      () => stampCombinedDiveSourceSlots(db, diveIds: diveIds),
    ),
    // Before the lone-download repair, which reads the duration.
    (
      'source durations',
      [db.diveDataSources],
      () => repairSourceBottomTimeDurations(db, diveIds: diveIds),
    ),
    (
      'lone downloads',
      [db.diveDataSources],
      () => repairLoneDownloadSources(db, diveIds: diveIds),
    ),
    (
      'duplicate profiles',
      [db.diveProfileSeries],
      () => demoteDuplicatePrimarySeries(db, diveIds: diveIds),
    ),
    ('last service dates', [db.equipment], () => repairLastServiceDates(db)),
    (
      'cylinder volumes',
      [db.equipmentAttributes],
      () => repairCylinderVolumeCubicFeet(db),
    ),
    if (clearTankLabels != null)
      ('cylinder names', [db.diveTanks], clearTankLabels),
    (
      'starting gas switches',
      [db.gasSwitches],
      () => removeRedundantStartingGasSwitches(
        db,
        diveIds: diveIds == null ? null : {...diveIds, ...?switchDiveIds},
      ),
    ),
    // Dives win: a merge that left a trip with no dates holding dives gives
    // it their days (issue #5287).
    (
      'trip dates',
      [db.trips],
      () async => (await repairUndatedTripsWithDives(
        db,
        sync,
        now: DateTime.now().millisecondsSinceEpoch,
      )).length,
    ),
    (
      'folded species',
      [db.species, db.sightings],
      () async => await foldCustomSpeciesTwins(db, sync) ? 1 : 0,
    ),
  ];

  var corrected = 0;
  final failures = <Object>[];
  for (final (name, tables, repair) in repairs) {
    try {
      // One that fails or is cut short leaves nothing half done, such as a
      // trip whose new dates are not marked for sync.
      final count = await db.transaction(repair);
      if (count == 0) continue;
      corrected += count;
      // Raw SQL, which Drift's streams do not see; tell open screens.
      db.notifyUpdates({
        for (final table in tables) TableUpdate.onTable(table),
      });
    } catch (error, stackTrace) {
      failures.add(error);
      _log.warning(
        'Repairing rows from an older build failed: $name',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
  return PeerRowRepairResult(
    corrected: corrected,
    failures: List.unmodifiable(failures),
  );
}

const _log = LoggerService('PeerRowRepairs');
