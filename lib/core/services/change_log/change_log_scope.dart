import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Where a change came from. A write with no scope is [manual].
enum ChangeLogSource {
  manual,
  import,
  download,
  rule,
  sync,
  automatic,
  revert,
  system,
  agent,
}

/// How long a scope or suppression holds without being renewed. The main
/// database is opened from two isolates and a job can be killed part way, so
/// a stale value must lapse by itself instead of mislabelling or silencing
/// later saves.
const Duration kChangeLogLease = Duration(minutes: 5);

/// The lease for one transaction that can outlast [kChangeLogLease], such as
/// applying a whole library. A renewal cannot run until the transaction
/// ends, so a shorter lease would lapse part way through it.
const Duration kChangeLogLongLease = Duration(hours: 1);

const Duration _renewEvery = Duration(minutes: 1);

final _log = LoggerService.forClass(ChangeLogScope);

/// Labels stored on operations the app names itself, which the log page
/// translates when it shows them. Any other label is shown as written, such
/// as a dive computer's name.
abstract final class ChangeLogLabels {
  static const bulkEdit = 'bulk_edit';
  static const bulkDelete = 'bulk_delete';
  static const deletedRecord = 'deleted_record';

  /// A certification archived or restored from its page (issue #5601).
  static const archiveCertification = 'archive_certification';
  static const restoreCertification = 'restore_certification';
  static const merge = 'merge';
  static const undoMerge = 'undo_merge';
  static const undoRule = 'undo_rule';
  static const reparse = 'reparse';

  /// A dive rewritten from the file it was imported from (issue #5518).
  static const resync = 'resync';
  static const splitDive = 'split_dive';
  static const gearTransfer = 'gear_transfer';
  static const mediaRepair = 'media_repair';
  static const marineLifeId = 'marine_life_id';
  static const speciesReview = 'species_review';
  static const gearFileConversion = 'gear_file_conversion';
  static const galleryBackfill = 'gallery_backfill';

  /// A connector's background poll linking new photos to dives (Immich).
  static const connectorPoll = 'connector_poll';
  static const mediaCleanup = 'media_cleanup';
  static const accountMigration = 'account_migration';
  static const qualityRepair = 'quality_repair';
  static const libraryAdopted = 'library_adopted';
  static const libraryReplaced = 'library_replaced';
  static const libraryRestored = 'library_restored';
  static const tableEditor = 'table_editor';
  static const removeSource = 'remove_source';

  /// The dive list's Set primary source on several dives (issue #6318).
  static const setPrimarySource = 'set_primary_source';
  static const removeDuplicateCylinders = 'remove_duplicate_cylinders';
  static const updatePlannedDives = 'update_planned_dives';

  /// Needless lines a Diving Log import wrote taken out of the notes (issue
  /// #6332).
  static const cleanImportNotes = 'clean_import_notes';

  /// A computer's dives made sidemount pairs by its stand-in setting (issue
  /// #5484).
  static const sidemountStandIn = 'sidemount_stand_in';

  /// The extra cylinders a backup computer added to dives (issue #6410).
  static const removeBackupCylinders = 'remove_backup_cylinders';

  /// The media library's bulk actions (issue #4527).
  static const moveMedia = 'move_media';
  static const unlinkMedia = 'unlink_media';
  static const removeGearPhotos = 'remove_gear_photos';

  /// A trip's chip-rated dives moved to its new visibility scale (issue
  /// #5543).
  static const visibilityReRate = 'visibility_re_rate';

  /// Settings > Data tools > Repair database (issue #6053).
  static const databaseRepair = 'database_repair';

  /// A download's new dives linked to the nearest own site, and the summary
  /// undoing it (issue #5967).
  static const autoSiteLink = 'auto_site_link';
  static const undoAutoSiteLink = 'undo_auto_site_link';
}

/// Tells the change log triggers what is happening (issue #3922).
///
/// Logging must never block work, so a null database or a failure here costs
/// only the log entry: the body still runs. A writer that must keep every
/// other writer out of its entry opens the scope inside its own write
/// transaction instead, as a re-parse and a resync do, so the operation and
/// the context roll back with a failed body. Otherwise call these outside any
/// transaction the body opens, so a failed body cannot discard the operation
/// row or the context reset.
abstract final class ChangeLogScope {
  /// In a scope's zone, so a bulk action can tell it is part of one.
  static final _scopeKey = Object();

  /// Set inside a [suppressed] body to the token of the suppression it
  /// runs under, so a suppression started there can tell its caller's from
  /// another job's or one a job that died left in the shared row.
  static final _suppressionKey = Object();

  /// The tokens of the suppressions this process holds, by database. A
  /// database's shared row ends only when its last one does: a job ending
  /// while another still runs would otherwise log the rest of the other's
  /// body. Replaced whole on each change, never changed in place.
  static Map<AppDatabase, Set<Object>> _holders = const {};

  static Set<Object> _heldOn(AppDatabase db) => _holders[db] ?? const {};

  /// Files [token] as a holder of [db]'s suppression.
  static void _hold(AppDatabase db, Object token) =>
      _holders = Map.unmodifiable({
        ..._holders,
        db: Set<Object>.unmodifiable({..._heldOn(db), token}),
      });

  /// Takes [token] off [db]'s holders; true when none is left.
  static bool _letGo(AppDatabase db, Object token) {
    final rest = {
      for (final held in _heldOn(db))
        if (!identical(held, token)) held,
    };
    _holders = Map.unmodifiable({
      for (final MapEntry(:key, :value) in _holders.entries)
        if (!identical(key, db)) key: value,
      if (rest.isNotEmpty) db: Set<Object>.unmodifiable(rest),
    });
    return rest.isEmpty;
  }

  /// The operation of the scope running in this zone.
  static String? get currentOperationId => Zone.current[_scopeKey] as String?;

  /// Runs [body] with its changes filed under one new operation.
  ///
  /// Given [reopenId], the scope files under that operation instead: it is
  /// created when missing and reopened when it exists, so several short
  /// scopes make one entry (a batch of Find species runs, issue #5127)
  /// while each holds the context only for its own body.
  static Future<T> run<T>(
    AppDatabase? db, {
    required ChangeLogSource source,
    String? label,
    String? deviceId,
    String? revertOfId,
    String? reopenId,
    Duration lease = kChangeLogLease,
    required Future<T> Function() body,
  }) async {
    if (db == null) return body();
    // An operation the diver undid is never added to: that would file new
    // changes under an entry shown as undone, out of reach of its undo. Nor
    // is one whose state cannot be read: a batch may then split into more
    // than one entry, each still undoable, rather than add to an undone one.
    Future<({String id, ({String? id})? previous})> openAs(
      String? reuse,
    ) async {
      final reopen = reuse != null && !await _isReverted(db, reuse);
      final operationId = reopen ? reuse : const Uuid().v4();
      final previous = await _open(
        db,
        operationId: operationId,
        reopen: reopen,
        source: source,
        label: label,
        deviceId: deviceId,
        revertOfId: revertOfId,
        lease: lease,
      );
      return (id: operationId, previous: previous);
    }

    final ({String id, ({String? id})? previous}) opened;
    if (reopenId == null) {
      opened = await openAs(null);
    } else {
      // Checked and reopened in one transaction: an undo marks the entry
      // in one of its own (the revert service's _finish), so it lands
      // wholly before (and this files under a new operation) or wholly
      // after, when it sees the scope live and leaves the entry open.
      try {
        opened = await db.transaction(() => openAs(reopenId));
      } catch (error, stackTrace) {
        _log.warning(
          'Could not reopen a change log operation',
          error: error,
          stackTrace: stackTrace,
        );
        return run(
          db,
          source: source,
          label: label,
          deviceId: deviceId,
          revertOfId: revertOfId,
          lease: lease,
          body: body,
        );
      }
    }
    final operationId = opened.id;
    final previous = opened.previous;
    final renewal = previous == null
        ? null
        : Timer.periodic(
            _renewEvery,
            (_) => _renewScope(db, operationId, lease),
          );
    try {
      return await runZoned(body, zoneValues: {_scopeKey: operationId});
    } finally {
      renewal?.cancel();
      if (previous != null) await _close(db, operationId, previous.id, lease);
    }
  }

  /// A diver's bulk action: one operation of its own, or part of the scope
  /// already running, so that undoing an import through `bulkDeleteDives`
  /// files under the undo. A batch can pass [reopenId] to group several
  /// short write transactions under one operation.
  static Future<T> bulk<T>(
    AppDatabase? db, {
    required String label,
    String? reopenId,
    required Future<T> Function() body,
  }) {
    if (Zone.current[_scopeKey] != null) return body();
    return run(
      db,
      source: ChangeLogSource.manual,
      label: label,
      reopenId: reopenId,
      body: body,
    );
  }

  /// A background job: one [ChangeLogSource.automatic] operation, or part of
  /// the scope already running. Without this a job's writes would look like
  /// the diver's. Keep [body] to the writes: anything the diver saves while
  /// it runs gets its label. [operationId] files it under that operation,
  /// created or reopened ([run]'s `reopenId`).
  static Future<T> automatic<T>(
    AppDatabase? db, {
    required String label,
    String? operationId,
    required Future<T> Function() body,
  }) {
    if (Zone.current[_scopeKey] != null) return body();
    return run(
      db,
      source: ChangeLogSource.automatic,
      label: label,
      reopenId: operationId,
      body: body,
    );
  }

  /// Runs [body] with the triggers silenced, then records one summary
  /// operation. For a full library write on a device with none of its own,
  /// which would otherwise log the whole library.
  ///
  /// With [recordSummary] false nothing is recorded at all: for a write the
  /// diver did not make and would not recognise, such as remembering what
  /// the catalogue said for links they already have (issue #5218).
  static Future<T> suppressed<T>(
    AppDatabase? db, {
    required String label,
    required ChangeLogSource source,
    int? Function(T result)? summaryCount,
    Duration lease = kChangeLogLease,
    bool recordSummary = true,
    required Future<T> Function() body,
  }) async {
    if (db == null) return body();
    // Inside the body of another suppression still in place, such as a
    // library adoption running a data repair that silences its own writes
    // (issue #5702), that one is left as it stands: ending it here would log
    // the rest of its body. Work left over from a suppression that ended
    // holds its own, as does a caller meeting another job's lease or one a
    // job that died left behind.
    final outer = Zone.current[_suppressionKey];
    final nested =
        outer != null && _heldOn(db).contains(outer) && await _isSuppressed(db);
    final token = Object();
    final held = !nested && await _suppress(db, lease);
    if (held) _hold(db, token);
    final renewal = held
        ? Timer.periodic(_renewEvery, (_) => _suppress(db, lease))
        : null;
    Future<void> release() async {
      renewal?.cancel();
      if (!held) return;
      if (_letGo(db, token)) await _endSuppression(db);
    }

    final T result;
    try {
      result = await runZoned(
        body,
        zoneValues: {_suppressionKey: held ? token : outer},
      );
    } catch (_) {
      await release();
      rethrow;
    }
    await release();
    if (!recordSummary) return result;
    await summary(
      db,
      label: label,
      source: source,
      count: summaryCount?.call(result),
    );
    return result;
  }

  @visibleForTesting
  static Future<bool> isRevertedForTesting(AppDatabase db, String id) =>
      _isReverted(db, id);

  /// Whether [operationId] was undone; true when it cannot be read, so an
  /// operation of unknown state is never reopened (a new one is filed).
  static Future<bool> _isReverted(AppDatabase db, String operationId) async {
    try {
      final row = await (db.select(
        db.changeLogOperations,
      )..where((o) => o.id.equals(operationId))).getSingleOrNull();
      return row?.revertedById != null;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not read a change log operation',
        error: error,
        stackTrace: stackTrace,
      );
      return true;
    }
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static int _expiry(Duration lease) => _now() + lease.inMilliseconds;

  /// Files the operation and points the context at it. Returns the operation
  /// it replaced, or null when the context could not be written.
  static Future<({String? id})?> _open(
    AppDatabase db, {
    required String operationId,
    bool reopen = false,
    required ChangeLogSource source,
    required String? label,
    required String? deviceId,
    required String? revertOfId,
    required Duration lease,
  }) async {
    try {
      final now = _now();
      await db
          .into(db.changeLogOperations)
          .insert(
            ChangeLogOperationsCompanion.insert(
              id: operationId,
              source: source.name,
              label: Value(label),
              deviceId: Value(deviceId),
              revertOfId: Value(revertOfId),
              startedAt: now,
              endedAt: now,
            ),
            // Reopened: it keeps when it started and what it holds.
            onConflict: reopen
                ? DoUpdate(
                    (_) => ChangeLogOperationsCompanion(
                      closed: const Value(false),
                      endedAt: Value(now),
                    ),
                  )
                : null,
          );
      // A lapsed lease is a job that died, so it is not handed back later.
      final context = await db
          .customSelect(
            'SELECT CASE WHEN scope_expires_at > ? THEN operation_id END '
            'AS operation_id FROM change_log_context WHERE id = 1',
            variables: [Variable<int>(now)],
          )
          .getSingle();
      await db.customStatement(
        'UPDATE change_log_context SET operation_id = ?, scope_expires_at = ? '
        'WHERE id = 1',
        [operationId, _expiry(lease)],
      );
      return (id: context.data['operation_id'] as String?);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not open a change log scope',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static Future<void> _renewScope(
    AppDatabase db,
    String operationId,
    Duration lease,
  ) async {
    try {
      await db.customStatement(
        'UPDATE change_log_context SET scope_expires_at = ? '
        'WHERE id = 1 AND operation_id = ?',
        [_expiry(lease), operationId],
      );
    } catch (error, stackTrace) {
      _log.warning(
        'Could not renew a change log scope',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Closes the operation and hands the context back, unless another scope
  /// has taken it. An outer scope that ended meanwhile is not restored, or
  /// later saves would join a finished operation until the lease ran out.
  static Future<void> _close(
    AppDatabase db,
    String operationId,
    String? previousId,
    Duration lease,
  ) async {
    try {
      await (db.update(
        db.changeLogOperations,
      )..where((o) => o.id.equals(operationId))).write(
        ChangeLogOperationsCompanion(
          closed: const Value(true),
          endedAt: Value(_now()),
        ),
      );
      await db.customStatement(
        'UPDATE change_log_context SET '
        'operation_id = (SELECT id FROM change_log_operations '
        'WHERE id = ?1 AND closed = 0), '
        'scope_expires_at = CASE WHEN EXISTS (SELECT 1 FROM '
        'change_log_operations WHERE id = ?1 AND closed = 0) THEN ?2 END '
        'WHERE id = 1 AND operation_id = ?3',
        [previousId, _expiry(lease), operationId],
      );
    } catch (error, stackTrace) {
      _log.warning(
        'Could not close a change log scope',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Whether the suppression was written.
  static Future<bool> _suppress(AppDatabase db, Duration lease) async {
    try {
      await db.customStatement(
        'UPDATE change_log_context SET suppressed_until = ? WHERE id = 1',
        [_expiry(lease)],
      );
      return true;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not suppress the change log',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// Whether a suppression whose lease has not lapsed is in place. False
  /// when it cannot be read, so the caller suppresses as it would alone.
  static Future<bool> _isSuppressed(AppDatabase db) async {
    try {
      final row = await db
          .customSelect(
            'SELECT COALESCE(suppressed_until, 0) > ? AS live '
            'FROM change_log_context WHERE id = 1',
            variables: [Variable<int>(_now())],
          )
          .getSingleOrNull();
      return row?.read<int>('live') == 1;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not read the change log suppression',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  static Future<void> _endSuppression(AppDatabase db) async {
    try {
      await db.customStatement(
        'UPDATE change_log_context SET suppressed_until = NULL WHERE id = 1',
      );
    } catch (error, stackTrace) {
      _log.warning(
        'Could not end a suppression',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Records one entry for writes the log did not see. A summary has no
  /// events of its own, so it takes the highest event id to sort where it
  /// happened, and always has a count, which is what marks it.
  static Future<void> summary(
    AppDatabase db, {
    required String label,
    required ChangeLogSource source,
    int? count,
  }) async {
    try {
      final newest = await db
          .customSelect('SELECT MAX(id) AS id FROM change_log_events')
          .getSingle();
      final now = _now();
      await db
          .into(db.changeLogOperations)
          .insert(
            ChangeLogOperationsCompanion.insert(
              id: const Uuid().v4(),
              source: source.name,
              label: Value(label),
              startedAt: now,
              endedAt: now,
              lastEventId: Value(newest.data['id'] as int? ?? 0),
              summaryCount: Value(count ?? 0),
              closed: const Value(true),
            ),
          );
    } catch (error, stackTrace) {
      _log.warning(
        'Could not write a change log summary',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
