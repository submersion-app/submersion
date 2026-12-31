import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// Keeps the diver's own profile events through the paths that replace a
/// dive's events wholesale (#4109): a file resync, a computer re-parse and a
/// native re-download each delete the computer's rows and re-insert the
/// fresh parse, but a row with `source = user` (an annotation, a hand-added
/// bookmark) is nobody's to replace.
///
/// No scope tombstone reaches a user row on any peer this device syncs with:
/// both the merge (`EventScopeCoverage.covers`) and the applier exempt
/// `source = user` from v337 (#4114), and the compatibility floor
/// (`AppDatabase.minimumCompatibleSchemaVersion`, 433) holds every older
/// reader. So [deleteReplacedEvents] leaves the user rows' clocks alone: a
/// fresh stamp would only make this device's stale copy beat an annotation
/// another device moved or deleted.

/// The where clause that leaves user-authored rows alone.
Expression<bool> nonUserEvent($DiveProfileEventsTable t) =>
    t.source.equals(EventSource.user.name).not();

/// The ids of the dive's events that are not user-authored.
Future<List<String>> nonUserEventIds(AppDatabase db, String diveId) {
  final query = db.selectOnly(db.diveProfileEvents)
    ..addColumns([db.diveProfileEvents.id])
    ..where(
      db.diveProfileEvents.diveId.equals(diveId) &
          nonUserEvent(db.diveProfileEvents),
    );
  return query.map((row) => row.read(db.diveProfileEvents.id)!).get();
}

/// Which of [ids] already name an event row, on any dive but [exceptDiveId].
/// A backup carries each event's own id (#4109), which a second copy of the
/// row cannot share.
Future<Set<String>> takenProfileEventIds(
  AppDatabase db,
  Iterable<String> ids, {
  String? exceptDiveId,
}) async {
  final events = db.diveProfileEvents;
  final taken = <String>{};
  for (final chunk in seriesIdChunks(ids.toSet().toList())) {
    final query = db.selectOnly(events)
      ..addColumns([events.id])
      ..where(
        events.id.isIn(chunk) &
            (exceptDiveId == null
                ? const Constant(true)
                : events.diveId.equals(exceptDiveId).not()),
      );
    taken.addAll(await query.map((row) => row.read(events.id)!).get());
  }
  return taken;
}

/// Deletes the computer-written events of [diveId] that a rewrite replaces,
/// and tombstones exactly those, returning how many went.
///
/// Every non-user event goes, or with [onlyComputer] only those [computerId]
/// recorded (a dive another computer shares). The diver's own rows stay
/// (#4109). The tombstones cover what was deleted and nothing more: one scope
/// for [computerId]'s events (#1926), and one tombstone per deleted row that
/// carries another computer or none. A dive-wide scope also took, on a peer,
/// the events of a computer this device never saw on the dive, such as one
/// another device combined into it before the two synced, and the rewrite
/// had replaced none of them.
///
/// The caller inserts the fresh events after this, so their clocks are newer
/// than the scope and a peer applying it keeps them.
Future<int> deleteReplacedEvents({
  required AppDatabase db,
  required SyncRepository sync,
  required String diveId,
  required String? computerId,
  bool onlyComputer = false,
}) async {
  final events = db.diveProfileEvents;
  final query = db.selectOnly(events)
    ..addColumns([events.id, events.computerId])
    ..where(
      events.diveId.equals(diveId) &
          nonUserEvent(events) &
          (onlyComputer
              ? events.computerId.equalsNullable(computerId)
              : const Constant(true)),
    );
  final rows = [
    for (final row in await query.get())
      (id: row.read(events.id)!, computerId: row.read(events.computerId)),
  ];
  if (rows.isEmpty) return 0;
  for (final chunk in seriesIdChunks([for (final r in rows) r.id])) {
    await (db.delete(events)..where((t) => t.id.isIn(chunk))).go();
  }
  final scoped =
      computerId != null && rows.any((r) => r.computerId == computerId);
  if (scoped) {
    await sync.logScopedDeletion(
      EventScopeTombstone(diveId: diveId, computerId: computerId),
    );
  }
  await sync.logDeletions(
    entityType: 'diveProfileEvents',
    recordIds: [
      for (final r in rows)
        if (!scoped || r.computerId != computerId) r.id,
    ],
  );
  return rows.length;
}
