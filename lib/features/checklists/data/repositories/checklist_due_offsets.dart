import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/checklists/domain/services/checklist_rows.dart';

/// Gives the checklist items of trip [tripId] the due dates their template
/// offsets name, counted back from [tripStart], and returns how many it
/// wrote (issue #5287). Only an item with an offset and no due date is
/// written: one applied while the trip had no dates. A due date already
/// there, set by the template or by hand, stays.
///
/// With [sync], each written item is stamped for sync, as a save on this
/// device is; every current caller passes it, the repair after a sync apply
/// included (through the trip date stretch). Without it the write is local
/// and nothing is published.
///
/// Opens no transaction; Drift's update notifies the checklist streams.
Future<int> fillChecklistDueDatesFromOffsets(
  AppDatabase db,
  String tripId,
  DateTime tripStart, {
  SyncRepository? sync,
  required int now,
}) async {
  final checklistIds = db.selectOnly(db.tripChecklists)
    ..addColumns([db.tripChecklists.id])
    ..where(db.tripChecklists.tripId.equals(tripId));
  final rows =
      await (db.select(db.tripChecklistItems)..where(
            (t) =>
                t.checklistId.isInQuery(checklistIds) &
                t.dueDate.isNull() &
                t.dueOffsetDays.isNotNull(),
          ))
          .get();
  for (final row in rows) {
    final due = dueDateFromOffset(tripStart, row.dueOffsetDays!);
    await (db.update(
      db.tripChecklistItems,
    )..where((t) => t.id.equals(row.id))).write(
      TripChecklistItemsCompanion(
        dueDate: Value(due.millisecondsSinceEpoch),
        updatedAt: sync == null ? const Value.absent() : Value(now),
      ),
    );
    await sync?.markRecordPending(
      entityType: 'tripChecklistItems',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }
  return rows.length;
}

/// Takes back what [fillChecklistDueDatesFromOffsets] wrote for trip
/// [tripId] dated from [tripStart], and returns how many it cleared (issue
/// #5287): an item whose due date is the one its offset gives from that
/// start goes back to none. Any other due date stays, a date set by hand
/// included. For undoing a stretch that dated a trip with no dates.
///
/// Stamped for sync with [sync], as the fill is. Opens no transaction.
Future<int> clearChecklistDueDatesFromOffsets(
  AppDatabase db,
  String tripId,
  DateTime tripStart, {
  SyncRepository? sync,
  required int now,
}) async {
  final checklistIds = db.selectOnly(db.tripChecklists)
    ..addColumns([db.tripChecklists.id])
    ..where(db.tripChecklists.tripId.equals(tripId));
  final rows =
      await (db.select(db.tripChecklistItems)..where(
            (t) =>
                t.checklistId.isInQuery(checklistIds) &
                t.dueDate.isNotNull() &
                t.dueOffsetDays.isNotNull(),
          ))
          .get();
  var cleared = 0;
  for (final row in rows) {
    final filled = dueDateFromOffset(tripStart, row.dueOffsetDays!);
    if (row.dueDate != filled.millisecondsSinceEpoch) continue;
    await (db.update(
      db.tripChecklistItems,
    )..where((t) => t.id.equals(row.id))).write(
      TripChecklistItemsCompanion(
        dueDate: const Value(null),
        updatedAt: sync == null ? const Value.absent() : Value(now),
      ),
    );
    await sync?.markRecordPending(
      entityType: 'tripChecklistItems',
      recordId: row.id,
      localUpdatedAt: now,
    );
    cleared++;
  }
  return cleared;
}
