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
    DiveWorkoutMapper mapper = const DiveWorkoutMapper(),
    DateTime Function()? clock,
  }) : _service = service,
       _records = records,
       _loadDive = loadDive,
       _loadFacts = loadFacts,
       _mapper = mapper,
       _clock = clock ?? DateTime.now;

  static final _log = LoggerService.forClass(HealthExportRunner);

  final HealthExportService _service;
  final HealthExportRecordStore _records;
  final Future<Dive?> Function(String diveId) _loadDive;
  final Future<DiveExportFacts?> Function(String diveId) _loadFacts;
  final DiveWorkoutMapper _mapper;
  final DateTime Function() _clock;

  /// Saves the dive [diveId]. A dive already saved at its current version is
  /// left alone, as is one found earlier, at its current version, to be a
  /// dive Health must not hold. A saved dive Health must no longer hold has
  /// its workout deleted. With [diverId], a dive that belongs to another
  /// diver is one Health must no longer hold. Without [prompt] the permission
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
      if (facts.recordedByAppleWatch ||
          (diverId != null && facts.diverId != diverId)) {
        return await _drop(diveId, version);
      }
      final record = _records.recordFor(diveId);
      if (record != null && record.syncVersion >= version) {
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
      final uuid = await _service.saveWorkout(payload);
      await _records.save(
        HealthExportRecord(
          diveId: diveId,
          workoutUuid: uuid,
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
  final _stillHeld = <String, int>{};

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
      final movedDiver =
          record.diverId != null && facts.diverId != record.diverId;
      if (facts.recordedByAppleWatch || movedDiver) {
        return await _drop(diveId, version);
      }
      if (record.syncVersion >= version || _stillHeld[diveId] == version) {
        return HealthExportOutcome.upToDate;
      }
      final dive = await _loadDive(diveId);
      if (dive == null) return HealthExportOutcome.failed;
      if (_mapper.map(dive, syncVersion: version) == null) {
        return await _drop(diveId, version);
      }
      _stillHeld[diveId] = version;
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
      await _records.remove(diveId);
    }
    await _records.skip(diveId, version);
    return saved
        ? HealthExportOutcome.removed
        : HealthExportOutcome.notExportable;
  }
}
