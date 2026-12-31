import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// Marks [diveId]'s cylinders as accounted for against [sourceId] (null for
/// a dive with no source row), so a resync or re-parse adds a cylinder the
/// file or computer gained (issue #5520). A dive with no record takes every
/// cylinder nothing pairs with for one the diver removed.
Future<void> markCylindersAccounted(
  AppDatabase db,
  String diveId, {
  String? sourceId,
}) => (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
  DivesCompanion(
    removedCylinders: Value(
      const RemovedCylinders().reconciledFor(sourceId).encode(),
    ),
  ),
);
