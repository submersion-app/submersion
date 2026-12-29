import 'dart:math' as math;

import 'package:submersion/features/dive_energy/data/services/dive_energy_exporter.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/dive_import/domain/services/dive_workout_mapper.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// How saving one dive to Apple Health went.
enum HealthExportOutcome {
  /// Saved, and recorded on this device.
  saved,

  /// Already saved at its current version; nothing was sent.
  upToDate,

  /// A dive Health must not hold: planned, a draft, from Apple Health
  /// itself, also recorded by the diver's Apple Watch, or with no length.
  notExportable,

  /// A dive saved earlier that Health must no longer hold: its workout was
  /// deleted.
  removed,

  /// No Apple Health on this device.
  unavailable,

  /// The diver has not allowed Submersion to save workouts.
  denied,

  /// The dive is gone, or Health refused the workout.
  failed,
}

/// Saves dives to Apple Health and records what it saved (issue #2931).
/// Never throws: every failure is an outcome.
class HealthExportRunner {
  HealthExportRunner({
    required HealthExportService service,
    required HealthExportRecordStore records,
    required Future<Dive?> Function(String diveId) loadDive,
    required Future<DiveExportFacts?> Function(String diveId) loadFacts,
    Future<bool> Function(String diverId)? diverExists,
    DiveWorkoutMapper mapper = const DiveWorkoutMapper(),
    DateTime Function()? clock,
    this.energy,
  }) : _service = service,
       _records = records,
       _loadDive = loadDive,
       _loadFacts = loadFacts,
       _diverExists = diverExists ?? _anyDiverExists,
       _mapper = mapper,
       _clock = clock ?? DateTime.now;

  static Future<bool> _anyDiverExists(String _) async => true;

  static final _log = LoggerService.forClass(HealthExportRunner);

  final DiveEnergyExporter? energy;
  final HealthExportService _service;
  final HealthExportRecordStore _records;
  final Future<Dive?> Function(String diveId) _loadDive;
  final Future<DiveExportFacts?> Function(String diveId) _loadFacts;

  /// Whether a diver profile is still in the log. A dive moved away from a
  /// diver who is gone was merged into another profile, not handed to
  /// another diver, so its workout stays.
  final Future<bool> Function(String diverId) _diverExists;
  final DiveWorkoutMapper _mapper;
  final DateTime Function() _clock;

  /// Saves the dive [diveId]. A dive already saved at its current version is
  /// left alone, as is one found earlier, at its current version, to be a
  /// dive Health must not hold. A saved dive Health must no longer hold has
  /// its workout deleted. With [diverId], a dive that moved to another diver
  /// has its workout deleted too, unless [diverId] is a profile since merged
  /// into another. Without [prompt] the permission
  /// is checked, never asked for: a background save must not put a sheet in
  /// front of the diver.
  Future<HealthExportOutcome> exportDive(
    String diveId, {
    String? diverId,
    bool prompt = true,
  }) async {
    try {
      if (!await _service.isAvailable()) return HealthExportOutcome.unavailable;
      final facts = await _loadFacts(diveId);
      if (facts == null) return HealthExportOutcome.failed;
      final version = facts.syncVersion;
      if (facts.recordedByAppleWatch || facts.energyRevision == 'external') {
        return await _drop(diveId, version);
      }
      if (diverId != null && facts.diverId != diverId) {
        return await _diverExists(diverId)
            ? await _release(diveId)
            : HealthExportOutcome.upToDate;
      }
      final record = _records.recordFor(diveId);
      if (record != null &&
          record.syncVersion >= version &&
          record.energyRevision == facts.energyRevision) {
        return HealthExportOutcome.upToDate;
      }
      if ((_records.skippedVersion(diveId) ?? -1) >= version) {
        return HealthExportOutcome.notExportable;
      }
      final dive = await _loadDive(diveId);
      if (dive == null) return HealthExportOutcome.failed;
      final payload = _mapper.map(dive, syncVersion: version);
      if (payload == null) return await _drop(diveId, version);
      final allowed = prompt
          ? await _service.requestAuthorization()
          : await _service.canSave();
      if (!allowed) {
        return HealthExportOutcome.denied;
      }
      final kcal = await energy?.resolve(dive, facts.energyRevision);
      // The native version must advance even when only local energy changed.
      // Derive it from the last successful receipt so a failed retry reuses it.
      var nativeVersion = record == null
          ? version
          : math.max(
              version,
              (record.workoutVersion ?? record.syncVersion) + 1,
            );
      nativeVersion = math.max(nativeVersion, _records.versionFloor(diveId));
      Future<String> save() => _service.saveWorkout(
        payload.copyWith(activeKilocalories: kcal, syncVersion: nativeVersion),
      );
      late final String uuid;
      try {
        uuid = await save();
      } on HealthExportException catch (e) {
        // Health saved an earlier correction but its receipt never committed.
        // Do not acknowledge a different calorie value at the same version.
        if (e.code != 'energyVersionConflict') rethrow;
        nativeVersion++;
        await _records.reserveVersion(diveId, nativeVersion);
        uuid = await save();
      }
      if (kcal != null) {
        await energy!.repository.recordExport(
          diveId: diveId,
          fingerprint: '$nativeVersion',
          activeKilocalories: kcal,
          externalRecordId: uuid,
        );
      } else {
        await energy?.repository.forgetExport(diveId);
      }
      await _records.save(
        HealthExportRecord(
          diveId: diveId,
          workoutUuid: uuid,
          energyRevision: facts.energyRevision,
          workoutVersion: nativeVersion == version ? null : nativeVersion,
          syncVersion: version,
          exportedAt: _clock().toUtc(),
          diverId: facts.diverId,
        ),
      );
      return HealthExportOutcome.saved;
    } on HealthExportException catch (e) {
      return _refused(diveId, e);
    } catch (e, stackTrace) {
      return _crashed(diveId, e, stackTrace);
    }
  }

  /// Versions of saved dives that [releaseIfUnheld] found still fit for
  /// Health, so a dive edited while saving is off is loaded once per
  /// version, not on every sweep.
  Map<String, int> _stillHeld = const {};

  /// With saving off: deletes the workout saved for [diveId] if Health must
  /// no longer hold it (planned, a draft, merged with the diver's Apple
  /// Watch recording, or moved to another diver), and never saves anything.
  /// A dive edited since it was saved keeps its earlier workout.
  Future<HealthExportOutcome> releaseIfUnheld(String diveId) async {
    try {
      final record = _records.recordFor(diveId);
      if (record == null) return HealthExportOutcome.upToDate;
      if (!await _service.isAvailable()) return HealthExportOutcome.unavailable;
      final facts = await _loadFacts(diveId);
      if (facts == null) return HealthExportOutcome.failed;
      final version = facts.syncVersion;
      if (facts.recordedByAppleWatch || facts.energyRevision == 'external') {
        return await _drop(diveId, version);
      }
      final savedFor = record.diverId;
      if (savedFor != null &&
          facts.diverId != savedFor &&
          await _diverExists(savedFor)) {
        return await _release(diveId);
      }
      if (record.syncVersion >= version || _stillHeld[diveId] == version) {
        return HealthExportOutcome.upToDate;
      }
      final dive = await _loadDive(diveId);
      if (dive == null) return HealthExportOutcome.failed;
      if (_mapper.map(dive, syncVersion: version) == null) {
        return await _drop(diveId, version);
      }
      _stillHeld = {..._stillHeld, diveId: version};
      return HealthExportOutcome.upToDate;
    } on HealthExportException catch (e) {
      return _refused(diveId, e);
    } catch (e, stackTrace) {
      return _crashed(diveId, e, stackTrace);
    }
  }

  HealthExportOutcome _refused(String diveId, HealthExportException e) {
    _log.warning('Apple Health refused dive $diveId: $e');
    return e.code == 'notAuthorized'
        ? HealthExportOutcome.denied
        : HealthExportOutcome.failed;
  }

  HealthExportOutcome _crashed(String diveId, Object e, StackTrace stackTrace) {
    _log.error(
      'Could not save dive $diveId to Apple Health',
      error: e,
      stackTrace: stackTrace,
    );
    return HealthExportOutcome.failed;
  }

  /// Deletes the workout saved for [diveId], a dive now another diver's.
  /// Nothing is noted as skipped: the dive itself may be saved, should the
  /// switch be bound to its new diver. A delete Health refuses throws,
  /// keeping the record so a later run tries again.
  Future<HealthExportOutcome> _release(String diveId) async {
    if (_records.recordFor(diveId) == null) {
      return HealthExportOutcome.notExportable;
    }
    await _service.deleteWorkout(diveId);
    await energy?.repository.forgetExport(diveId);
    await _records.remove(diveId);
    return HealthExportOutcome.removed;
  }

  /// Notes [diveId] at [version] as a dive Health must not hold, first
  /// deleting the workout saved for it earlier. A delete Health refuses
  /// throws, keeping the record so a later run tries again.
  Future<HealthExportOutcome> _drop(String diveId, int version) async {
    final saved = _records.recordFor(diveId) != null;
    if (!saved && _records.skippedVersion(diveId) == version) {
      return HealthExportOutcome.notExportable;
    }
    if (saved) {
      await _service.deleteWorkout(diveId);
      await energy?.repository.forgetExport(diveId);
      await _records.remove(diveId);
    }
    await _records.skip(diveId, version);
    return saved
        ? HealthExportOutcome.removed
        : HealthExportOutcome.notExportable;
  }
}
