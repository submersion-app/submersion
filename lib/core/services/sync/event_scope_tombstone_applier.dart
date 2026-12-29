import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

/// Applies a peer's [EventScopeTombstone]: deletes the events it covers and
/// stores it for relay.
class EventScopeTombstoneApplier {
  static final _log = LoggerService.forClass(EventScopeTombstoneApplier);

  /// Ids per DELETE, well under SQLite's bound-variable limit.
  static const int _chunkSize = 500;

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  EventScopeTombstoneApplier({
    AppDatabase? db,
    required SyncRepository syncRepository,
  }) : _dbOverride = db,
       _syncRepository = syncRepository;

  // Lazy, so a restore that swaps the DatabaseService database is picked up.
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// Deletes the events [deletion] covers and returns how many went. As on
  /// the per-row path, an event the same payload presents live is kept, and
  /// so is one pending here (an unpublished local edit) when it or the delete
  /// has no clock to order them by. [deletedAt] is the delete's time, already
  /// defaulted by the caller for an older peer that sent none.
  ///
  /// A delete of every event on the dive also covers those of a computer its
  /// device never had there: up to 1.8.8 a re-parse logged one, whatever this
  /// device had combined into the dive since. [sentComputers], the computers
  /// the same payload has events of by dive, tells which ones it replaced. A
  /// pending event of any other stays, as no device may hold a copy.
  Future<int> apply({
    required SyncDeletion deletion,
    required int deletedAt,
    required Set<String> pendingEventIds,
    required Set<String> contradictedEventIds,
    required Map<String, Set<String>> sentComputers,
  }) async {
    final scope = EventScopeTombstone.tryDecode(deletion.id);
    if (scope == null) {
      _log.warning('Ignoring malformed event scope tombstone ${deletion.id}');
      return 0;
    }
    final deleteHlc = tryParseHlc(deletion.hlc);
    // Only the columns the decision reads: a long dive carries hundreds of
    // events, and the rest of each row is never looked at.
    final events = _db.diveProfileEvents;
    final computerId = scope.computerId;
    final replaced = sentComputers[scope.diveId] ?? const <String>{};
    bool unseen(String? recordedBy) =>
        computerId == null &&
        recordedBy != null &&
        !replaced.contains(recordedBy);
    // A dive scope replaces the computer's events; the diver's own rows
    // (annotations, hand-added bookmarks) are never in it (#4109).
    final notUser = events.source.equals(EventSource.user.name).not();
    final query = _db.selectOnly(events)
      ..addColumns([events.id, events.hlc, events.createdAt, events.computerId])
      ..where(
        computerId == null
            ? events.diveId.equals(scope.diveId) & notUser
            : events.diveId.equals(scope.diveId) &
                  events.computerId.equals(computerId) &
                  notUser,
      );
    final doomed = <String>[];
    for (final row in await query.get()) {
      final id = row.read(events.id)!;
      if (contradictedEventIds.contains(id)) continue;
      final rowHlc = tryParseHlc(row.read(events.hlc));
      if (pendingEventIds.contains(id) &&
          (rowHlc == null ||
              deleteHlc == null ||
              unseen(row.read(events.computerId)))) {
        continue;
      }
      if (eventPredatesScopeDelete(
        rowHlc: rowHlc,
        rowCreatedAt: row.read(events.createdAt)!,
        deleteHlc: deleteHlc,
        deletedAt: deletedAt,
      )) {
        doomed.add(id);
      }
    }
    for (var i = 0; i < doomed.length; i += _chunkSize) {
      final chunk = doomed.sublist(i, (i + _chunkSize).clamp(0, doomed.length));
      await (_db.delete(
        _db.diveProfileEvents,
      )..where((t) => t.id.isIn(chunk))).go();
    }
    await _syncRepository.relayScopedDeletion(
      recordId: deletion.id,
      deletedAt: deletedAt,
      originHlc: deletion.hlc,
    );
    return doomed.length;
  }
}
