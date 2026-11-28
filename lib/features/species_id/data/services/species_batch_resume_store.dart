import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';

const _log = LoggerService('SpeciesBatchResume');

/// Keeps the dives a run over many dives had not finished, on this device
/// only, so it can carry on after the app was closed (issue #5127).
class SpeciesBatchResumeStore {
  SpeciesBatchResumeStore(this._prefs);

  static const key = 'species_batch_resume';

  final SharedPreferences _prefs;

  /// The batch kept, or null. Something unreadable is dropped.
  SpeciesBatchResume? read() {
    final raw = _prefs.getString(key);
    final resume = SpeciesBatchResume.tryParse(raw);
    if (resume == null && raw != null) unawaited(_prefs.remove(key));
    return resume;
  }

  /// Keeps [resume], or forgets the batch with null.
  Future<void> write(SpeciesBatchResume? resume) async {
    if (resume == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, resume.encode());
    }
  }

  /// Keeps what a batch hands over before each dive, with the logbook it
  /// belongs to; forgets it on null.
  Future<void> remember(
    SpeciesBatchRemaining? remaining, {
    required Future<String> Function() database,
  }) async {
    if (remaining == null) return write(null);
    await write(
      SpeciesBatchResume(
        dives: remaining.dives,
        onDeviceOnly: remaining.onDeviceOnly,
        fresh: remaining.fresh,
        discardDownloads: remaining.discardDownloads,
        database: await database(),
      ),
    );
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
