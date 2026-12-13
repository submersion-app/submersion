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
/// device is. Without it the write is local: the repair after a sync apply
/// dates a trip the same way on every device, and fills the same dates.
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
