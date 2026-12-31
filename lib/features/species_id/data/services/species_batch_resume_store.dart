import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';

const _log = LoggerService('SpeciesBatchResume');

/// Keeps the dives a run over many dives had not finished, on this device
/// only, so it can carry on after the app was closed (issue #5127).
///
/// Two files of its own: the planned list, written once per batch, and how
/// many of its dives are done, a few bytes written before each dive. Not
/// shared preferences: those rewrite the whole store on every write, which
/// for a 15,000-dive list would rewrite about a megabyte before each dive.
class SpeciesBatchResumeStore {
  SpeciesBatchResumeStore(this._directory);

  static const listFile = 'species_batch_resume.json';
  static const doneFile = 'species_batch_resume.done';

  final Future<Directory> Function() _directory;

  /// The planned list last written in full, to write only the count while
  /// the same batch goes on.
  List<PlannedDive>? _written;

  Future<File> _file(String name) async =>
      File(p.join((await _directory()).path, name));

  /// The batch kept, without the dives it finished, or null. Something
  /// unreadable, or a batch with nothing left, is dropped.
  Future<SpeciesBatchResume?> read() async {
    final list = await _file(listFile);
    if (!await list.exists()) return null;
    final String raw;
    try {
      raw = await list.readAsString();
    } on FileSystemException catch (e) {
      _log.debug('Could not read the kept batch', error: e);
      return null;
    }
    final kept = SpeciesBatchResume.tryParse(raw);
    if (kept == null) {
      await _clear();
      return null;
    }
    final skip = await _readDone();
    if (skip >= kept.dives.length) {
      await _clear();
      return null;
    }
    return skip == 0
        ? kept
        : SpeciesBatchResume(
            dives: kept.dives.sublist(skip),
            onDeviceOnly: kept.onDeviceOnly,
            fresh: kept.fresh,
            discardDownloads: kept.discardDownloads,
            database: kept.database,
            diverId: kept.diverId,
          );
  }

  Future<int> _readDone() async {
    try {
      final done = await _file(doneFile);
      if (!await done.exists()) return 0;
      final value = int.tryParse((await done.readAsString()).trim());
      return value == null || value < 0 ? 0 : value;
    } on FileSystemException {
      return 0;
    }
  }

  /// Keeps [resume] from its start, or forgets the batch with null.
  Future<void> write(SpeciesBatchResume? resume) async {
    _written = null;
    if (resume == null) return _clear();
    final list = await _file(listFile);
    await list.parent.create(recursive: true);
    // The count goes back to 0 first: closed between the two writes, the
    // old list then runs again from its start (its finished dives have
    // little left to do) rather than the new list skipping dives by the
    // old count. The list goes in whole by a rename, never half written.
    await _writeDone(0);
    final part = File('${list.path}.part');
    await part.writeAsString(resume.encode(), flush: true);
    await part.rename(list.path);
  }

  Future<void> _writeDone(int done) async =>
      (await _file(doneFile)).writeAsString('$done', flush: true);

  Future<void> _clear() async {
    for (final name in const [listFile, '$listFile.part', doneFile]) {
      final file = await _file(name);
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (e) {
        _log.debug('Could not clear the kept batch', error: e);
      }
    }
  }

  /// Keeps what a batch hands over before each dive, with the logbook and
  /// the diver it belongs to; forgets it on null.
  Future<void> remember(
    SpeciesBatchRemaining? remaining, {
    required Future<String> Function() database,
    Future<String?> Function()? diverId,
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
          diverId: diverId == null ? null : await diverId(),
        ),
      );
      _written = remaining.dives;
    }
    await _writeDone(remaining.done);
  }
}

/// How a kept batch names the logbook [databasePath]: relative to the
/// app's own support folder [supportDir]. On iOS the app's data container
/// can move to a new path when the app is updated, with the logbook still
/// the same file inside it; an absolute path would then read as another
/// logbook and drop the batch. A path that cannot be made relative (another
/// drive on Windows) stays absolute.
String speciesBatchLogbookKey(
  String databasePath, {
  required String supportDir,
}) {
  try {
    return p.relative(p.normalize(databasePath), from: p.normalize(supportDir));
  } on p.PathException {
    return databasePath;
  }
}

/// Carries on the batch [store] kept, at the app's start. Returns how many
/// dives it carries on with, or null when nothing was resumed.
///
/// Only into the logbook it was started in: with another open, what was
/// kept is dropped. Only for the diver who started it: with another diver
/// active it stays kept for when they are back. Without a model here
/// ([available] false) it stays kept for a later start. A batch already
/// going is left alone. The batch it carries on with files under a History
/// entry of its own.
Future<int?> resumeSpeciesBatch({
  required SpeciesBatchResumeStore store,
  required SpeciesBatchRun batch,
  required Future<String> Function() database,
  required Future<bool> Function() available,
  Future<String?> Function()? diverId,
}) async {
  try {
    final kept = await store.read();
    if (kept == null) return null;
    if (await database() != kept.database) {
      await store.write(null);
      return null;
    }
    // An active diver that cannot be told counts as another one.
    if (kept.diverId != null &&
        (diverId == null || await diverId() != kept.diverId)) {
      return null;
    }
    if (!await available()) return null;
    final started = batch.start(
      kept.plan,
      onDeviceOnly: kept.onDeviceOnly,
      fresh: kept.fresh,
      discardDownloads: kept.discardDownloads,
    );
    // Dives, not steps: a dive kept with its photos and videos as two
    // steps is one dive carried on (issue #5406).
    return started ? {for (final d in kept.dives) d.diveId}.length : null;
  } on Object catch (e) {
    _log.debug('Could not check the kept batch', error: e);
    return null;
  }
}
