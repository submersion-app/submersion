import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' show DiveTanksCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// What one fill wrote, enough to undo it.
class PlannedDiveFillOutcome {
  final String diveId;
  final DiveMergeSnapshot snapshot;
  final int? assignedDiveNumber;

  /// Downloaded tanks the fill appended with a role the computer read off
  /// the transmitter's name (issue #2595), so the import summary can say so:
  /// the fill does not go through the import service that counts them.
  final int nameDerivedRoleTanks;

  const PlannedDiveFillOutcome({
    required this.diveId,
    required this.snapshot,
    required this.assignedDiveNumber,
    this.nameDerivedRoleTanks = 0,
  });
}

/// Fills a planned dive (issue #2002) or a draft (issue #637) from a dive
/// computer download: the computer supplies the measured facts, the dive
/// keeps the human ones, and a draft keeps its tap positions (updateDive
/// leaves the position pair alone).
/// The classification lives in `planned_dive_fill_fields.dart`.
class PlannedDiveFillService {
  final DiveRepository _dives;
  final DiveComputerRepository _computers;
  final DiveImportService _import;
  final ProfileSeriesRepository _series;
  final DiveConsolidationService _consolidation;
  final _uuid = const Uuid();

  PlannedDiveFillService({
    DiveRepository? dives,
    DiveComputerRepository? computers,
    DiveImportService? importService,
    ProfileSeriesRepository? series,
    DiveConsolidationService? consolidation,
  }) : _dives = dives ?? DiveRepository(),
       _computers = computers ?? DiveComputerRepository(),
       _series = series ?? ProfileSeriesRepository(),
       _import =
           importService ??
           DiveImportService(
             repository: computers ?? DiveComputerRepository(),
             diveRepository: dives ?? DiveRepository(),
           ),
       _consolidation =
           consolidation ?? DiveConsolidationService(dives ?? DiveRepository());

  Future<PlannedDiveFillOutcome> fill({
    required String targetDiveId,
    required DownloadedDive dive,
    required String computerId,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
  }) async {
    final db = DatabaseService.instance.database;
    return db.transaction(() async {
      final planned = await _dives.getDiveById(targetDiveId);
      // A plan, or a draft marked at the site (issue #637).
      if (planned == null || !(planned.isPlanned || planned.isDraft)) {
        throw StateError('Dive $targetDiveId is neither a plan nor a draft');
      }
      final snapshot = await DiveMergeSnapshot.capture(db, [
        targetDiveId,
      ], targetDiveId);

      // 1. Drop the sketched or planner-generated curve and gas switches; the
      //    download is the record of what happened. A planned switch names no
      //    computer, so left here the analysis would apply it to the download.
      await _series.deleteForDive(targetDiveId);
      await _dives.deleteGasSwitchesForDive(targetDiveId);

      // 2. Measured facts onto the row, tanks reconciled by serial then mix.
      //    End pressures are read with the plan's own diver's surfacing
      //    setting, not the one the download was parsed with (issue #5000).
      final atSurfacing = await _import.loadTrimTankPressureAtSurfacing(
        planned.diverId,
      );
      final (tanks: mergedTanks, :replaced, :computerIndexes) = _mergeTanks(
        planned.tanks,
        [
          for (final tank in dive.tanks)
            tank.endPressureFor(atSurfacing: atSurfacing),
        ],
        computerId: computerId,
        starter: await readStarterCylinder(planned.diverId),
      );
      // The computer's bottom time, else the profile's, as a fresh download
      // gets: durationSeconds is the runtime, ascent and stops included
      // (issue #5184). The attach below leaves an existing row's alone.
      final bottomSeconds = BottomTimeCalculator.secondsForRecordedDive(
        reportedSeconds: dive.bottomTimeSeconds,
        samples: [
          for (final p in dive.profile)
            (timestamp: p.timeSeconds, depth: p.depth),
        ],
        totalDurationSeconds: dive.durationSeconds,
      );
      // None measured: a bottom time the diver set by hand stays theirs,
      // while the planner's own goes with its curve.
      final clearPlannedBottomTime =
          bottomSeconds == null &&
          !HandSetMarks.decode(
            planned.handSetFields,
          ).contains(HandSetField.bottomTime.name);
      final measured = planned.copyWith(
        entryTime: dive.startTime,
        exitTime: dive.startTime.add(Duration(seconds: dive.durationSeconds)),
        bottomTime: bottomSeconds == null
            ? null
            : Duration(seconds: bottomSeconds),
        clearBottomTime: clearPlannedBottomTime,
        runtime: Duration(seconds: dive.durationSeconds),
        maxDepth: dive.maxDepth,
        avgDepth: dive.avgDepth ?? planned.avgDepth,
        waterTemp: dive.minTemperature ?? planned.waterTemp,
        surfacePressure: dive.surfacePressure ?? planned.surfacePressure,
        gradientFactorLow: dive.gfLow ?? planned.gradientFactorLow,
        gradientFactorHigh: dive.gfHigh ?? planned.gradientFactorHigh,
        decoAlgorithm: dive.decoAlgorithm ?? planned.decoAlgorithm,
        decoConservatism: dive.decoConservatism ?? planned.decoConservatism,
        computerTissue: dive.computerTissue ?? planned.computerTissue,
        diveMode: dive.diveMode,
        tanks: mergedTanks,
        profile: const [],
      );
      await _dives.updateDive(measured);
      final sync = SyncRepository(database: db);
      // Each planned cylinder the download filled names the computer and the
      // index it read it at, as a downloaded cylinder does. updateDive never
      // writes either (they are computer-owned), and without them the attach
      // below and every later re-parse pair the computer's cylinders with
      // the plan's by position, which the plan's order does not follow.
      final linkedAt = DateTime.now().millisecondsSinceEpoch;
      for (final MapEntry(key: tankId, value: index)
          in computerIndexes.entries) {
        await (db.update(
          db.diveTanks,
        )..where((t) => t.id.equals(tankId))).write(
          DiveTanksCompanion(
            computerId: Value(computerId),
            sourceTankIndex: Value(index),
            hlc: Value(await sync.issueRowClock()),
          ),
        );
        await sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: tankId,
          localUpdatedAt: linkedAt,
        );
      }
      // The plan's hand-set values the download just replaced are the
      // computer's now, so their marks go (issue #4909); a value the
      // download did not report stays the diver's, mark and all.
      await clearHandSetMarks(db, targetDiveId, {
        HandSetField.entryTime,
        HandSetField.exitTime,
        if (bottomSeconds != null) HandSetField.bottomTime,
        HandSetField.runtime,
        HandSetField.maxDepth,
        HandSetField.diveMode,
        if (dive.avgDepth != null) HandSetField.avgDepth,
        if (dive.minTemperature != null) HandSetField.waterTemp,
        if (dive.gfLow != null) HandSetField.gradientFactorLow,
        if (dive.gfHigh != null) HandSetField.gradientFactorHigh,
        if (dive.decoAlgorithm != null) HandSetField.decoAlgorithm,
        if (dive.decoConservatism != null) HandSetField.decoConservatism,
      });
      // And a planned cylinder's pressures the download reported are the
      // computer's too (issue #5057).
      await clearCylinderHandSetMarks(
        db,
        replaced,
        issueRowClock: sync.issueRowClock,
      );

      // 3. Attach the download to this dive by id: profile, pressures,
      //    switches, events, the data source with its fingerprint, and the
      //    computer's gear links. The row keeps isPlanned until step 4 so
      //    the fuzzy matcher, which skips planned dives, cannot pair another
      //    download with it in between.
      await _import.attachToPlannedDive(
        dive,
        targetDiveId,
        computerId,
        settled: (
          gfLow: measured.gradientFactorLow,
          gfHigh: measured.gradientFactorHigh,
          decoAlgorithm: measured.decoAlgorithm,
          decoConservatism: measured.decoConservatism,
          computerTissue: measured.computerTissue,
        ),
        descriptorVendor: descriptorVendor,
        descriptorProduct: descriptorProduct,
        descriptorModel: descriptorModel,
        libdivecomputerVersion: libdivecomputerVersion,
        diverId: planned.diverId,
      );
      await _computers.attributeDiveToComputer(
        diveId: targetDiveId,
        computerId: computerId,
      );
      // The merge gave every cylinder the computer read a row, so no
      // cylinder of this source can have been removed before the record
      // existed: a re-parse then adds one a parser fix finds, as it does on
      // a downloaded dive (issue #5520).
      final source =
          await (db.select(db.diveDataSources)
                ..where(
                  (t) =>
                      t.diveId.equals(targetDiveId) &
                      t.computerId.equals(computerId),
                )
                ..limit(1))
              .getSingleOrNull();
      if (source != null) {
        await recordSourceAccounted(
          db,
          sync,
          diveId: targetDiveId,
          sourceId: source.id,
          now: DateTime.now().millisecondsSinceEpoch,
        );
      }

      // 4. Promote: clears the flag, takes the next dive number, and starts
      //    the dive when the computer did. The planned start was a guess, a
      //    draft's the moment the diver tapped at the site; left on the row
      //    the dive list showed it beside the computer's entry time on the
      //    dive's page (issue #5702), and a dive pushed back a day stayed on
      //    the planned day (issue #4003).
      await _dives.promoteToLoggedDive(
        targetDiveId,
        actualDateTime: dive.startTime,
      );
      final promoted = await _dives.getDiveById(targetDiveId);

      return PlannedDiveFillOutcome(
        diveId: targetDiveId,
        snapshot: snapshot,
        assignedDiveNumber: promoted?.diveNumber,
        nameDerivedRoleTanks: mergedTanks
            .where((t) => t.roleSource == TankRoleSource.transmitterName)
            .length,
      );
    });
  }

  /// Restores the planned dive from the snapshot: row, tanks, series,
  /// sources, events, switches and pressure series. The consolidation undo
  /// already does exactly this for a surviving target dive.
  Future<void> undo(PlannedDiveFillOutcome outcome) =>
      _consolidation.undo(outcome.snapshot);

  /// Planned tanks matched by transmitter serial first, then by gas mix
  /// ([sameCylinderGas]), receive the downloaded pressures; unmatched
  /// downloaded tanks are appended with fresh ids, since updateDive rejects
  /// blank ones, keeping the role the computer resolved. An unmatched planned
  /// tank that is the diver's untouched [starter] is a placeholder the
  /// new-dive form added, and is left out once the download recorded a
  /// cylinder (issue #5798); every other planned tank stays.
  ///
  /// [replaced] names, by planned tank id, the values the download wrote
  /// over the plan's. [computerIndexes] names, by planned tank id, the index
  /// of the downloaded cylinder each one took: the plan's order is the
  /// diver's, not [computerId]'s, so only that index routes the computer's
  /// pressure series and re-parses to the right cylinder. An appended tank
  /// carries its own.
  ({
    List<DiveTank> tanks,
    Map<String, Set<CylinderHandSetField>> replaced,
    Map<String, int> computerIndexes,
  })
  _mergeTanks(
    List<DiveTank> planned,
    List<DownloadedTank> downloaded, {
    required String computerId,
    StarterCylinder? starter,
  }) {
    final remaining = [...downloaded];
    final merged = <DiveTank>[];
    final replaced = <String, Set<CylinderHandSetField>>{};
    final computerIndexes = <String, int>{};
    for (final tank in planned) {
      DownloadedTank? hit;
      final wantedSerial = normalizeTransmitterSerial(tank.transmitterSerial);
      if (wantedSerial != null) {
        for (final d in remaining) {
          if (normalizeTransmitterSerial(d.transmitterSerial) == wantedSerial) {
            hit = d;
            break;
          }
        }
      }
      hit ??= remaining
          .where(
            (d) => sameCylinderGas(
              GasMix(o2: d.o2Percent, he: d.hePercent),
              tank.gasMix,
            ),
          )
          .firstOrNull;
      if (hit == null) {
        final placeholder =
            starter != null &&
            downloaded.isNotEmpty &&
            isUntouchedStarterCylinder(tank, starter);
        if (!placeholder) merged.add(tank);
        continue;
      }
      remaining.remove(hit);
      computerIndexes[tank.id] = hit.index;
      replaced[tank.id] = {
        if (hit.startPressure != null) CylinderHandSetField.startPressure,
        if (hit.endPressure != null) CylinderHandSetField.endPressure,
      };
      merged.add(
        tank.copyWith(
          startPressure: hit.startPressure ?? tank.startPressure,
          endPressure: hit.endPressure ?? tank.endPressure,
          transmitterSerial: hit.transmitterSerial ?? tank.transmitterSerial,
        ),
      );
    }
    // After every kept cylinder: a planned placeholder left out above frees
    // its order, so the list length can be a kept cylinder's order.
    var nextOrder = merged.fold(-1, (m, t) => t.order > m ? t.order : m) + 1;
    for (final d in remaining) {
      merged.add(
        DiveTank(
          id: _uuid.v4(),
          gasMix: GasMix(o2: d.o2Percent, he: d.hePercent),
          volume: d.volumeLiters,
          startPressure: d.startPressure,
          endPressure: d.endPressure,
          // The role the computer resolved, and whether it was only read
          // off the transmitter's name (issue #2595); a planned tank above
          // keeps the role the diver planned.
          role: TankRole.values.firstWhere(
            (r) => r.name == d.role,
            orElse: () => TankRole.backGas,
          ),
          roleSource: d.roleSource,
          transmitterSerial: d.transmitterSerial,
          order: nextOrder++,
          computerId: computerId,
          sourceTankIndex: d.index,
        ),
      );
    }
    return (
      tanks: merged,
      replaced: replaced,
      computerIndexes: computerIndexes,
    );
  }
}
