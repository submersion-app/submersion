import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';

const _log = LoggerService('SpeciesBatchResume');

/// Keeps the dives a run over many dives had not finished, on this device
/// only, so it can carry on after the app was closed (issue #5127).
class SpeciesBatchResumeStore {
  SpeciesBatchResumeStore(this._prefs);

  static const key = 'species_batch_resume';

  /// How many of the kept dives are finished, written on its own so the
  /// list is written once per batch.
  static const doneKey = 'species_batch_resume_done';

  final SharedPreferences _prefs;

  /// The planned list last written in full, to write only the count while
  /// the same batch goes on.
  List<PlannedDive>? _written;

  /// The batch kept, without the dives it finished, or null. Something
  /// unreadable is dropped.
  SpeciesBatchResume? read() {
    final raw = _prefs.getString(key);
    final kept = SpeciesBatchResume.tryParse(raw);
    if (kept == null) {
      if (raw != null) unawaited(_clear());
      return null;
    }
    final done = _prefs.get(doneKey);
    final skip = done is int && done > 0 ? done : 0;
    if (skip >= kept.dives.length) return null;
    return skip == 0
        ? kept
        : SpeciesBatchResume(
            dives: kept.dives.sublist(skip),
            onDeviceOnly: kept.onDeviceOnly,
            fresh: kept.fresh,
            discardDownloads: kept.discardDownloads,
            database: kept.database,
          );
  }

  /// Keeps [resume] from its start, or forgets the batch with null.
  Future<void> write(SpeciesBatchResume? resume) async {
    _written = null;
    if (resume == null) return _clear();
    await _prefs.setString(key, resume.encode());
    await _prefs.setInt(doneKey, 0);
  }

  Future<void> _clear() async {
    await _prefs.remove(key);
    await _prefs.remove(doneKey);
  }

  /// Keeps what a batch hands over before each dive, with the logbook it
  /// belongs to; forgets it on null.
  Future<void> remember(
    SpeciesBatchRemaining? remaining, {
    required Future<String> Function() database,
  }) async {
    if (remaining == null) return write(null);
    if (!identical(remaining.dives, _written)) {
      await write(
        SpeciesBatchResume(
          dives: remaining.dives,
          onDeviceOnly: remaining.onDeviceOnly,
          fresh: remaining.fresh,
          discardDownloads: remaining.discardDownloads,
          database: await database(),
        ),
      );
      _written = remaining.dives;
    }
    await _prefs.setInt(doneKey, remaining.done);
  }
}

/// Carries on the batch [store] kept, at the app's start. Returns how many
/// dives it carries on with, or null when nothing was resumed.
///
/// Only into the logbook it was started in: with another open, what was
/// kept is dropped. Without a model here ([available] false) it stays kept
/// for a later start. A batch already going is left alone. The batch it
/// carries on with files under a History entry of its own.
Future<int?> resumeSpeciesBatch({
  required SpeciesBatchResumeStore store,
  required SpeciesBatchRun batch,
  required Future<String> Function() database,
  required Future<bool> Function() available,
}) async {
  final kept = store.read();
  if (kept == null) return null;
  try {
    if (await database() != kept.database) {
      await store.write(null);
      return null;
    }
    if (!await available()) return null;
  } on Object catch (e) {
    _log.debug('Could not check the kept batch', error: e);
    return null;
  }
  final started = batch.start(
    kept.plan,
    onDeviceOnly: kept.onDeviceOnly,
    fresh: kept.fresh,
    discardDownloads: kept.discardDownloads,
  );
  return started ? kept.dives.length : null;
}
