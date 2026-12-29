import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// [backup], a dive's `removedCylinders` as a full backup carries it (see
/// `UddfRemovedCylinders`), as the record of the restored dive (issue
/// #5520): each source and computer the backup names by `<source>` ordinal
/// becomes the restored row's id ([sourceIdByOrdinal]) or computer
/// ([computerIdByOrdinal]).
///
/// An ordinal no restored source holds names nothing here: an accounted
/// source is dropped, leaving its dive unaccounted as a restore without the
/// record is, and a removed cylinder of an unknown computer is dropped
/// rather than kept with none, which would match every computer. Null when
/// nothing is left.
RemovedCylinders? restoredRemovedCylinders(
  Object? backup, {
  required Map<int, String> sourceIdByOrdinal,
  required Map<int, String?> computerIdByOrdinal,
}) {
  if (backup is! Map) return null;
  final reconciled = backup['reconciled'];
  final removed = backup['removed'];
  final record = RemovedCylinders(
    reconciled: {
      if (reconciled is List)
        for (final ordinal in reconciled.whereType<int>())
          ?sourceIdByOrdinal[ordinal],
    },
    removed: [
      if (removed is List)
        for (final entry in removed.whereType<Map>())
          ?_restoredCylinder(entry, computerIdByOrdinal),
    ],
  );
  return record.reconciled.isEmpty && record.removed.isEmpty ? null : record;
}

RemovedCylinder? _restoredCylinder(
  Map entry,
  Map<int, String?> computerIdByOrdinal,
) {
  final computer = entry['computer'];
  if (computer == null) return RemovedCylinder.fromJson(entry);
  final computerId = computer is int ? computerIdByOrdinal[computer] : null;
  if (computerId == null) return null;
  return RemovedCylinder.fromJson({...entry, 'computer': computerId});
}

/// Writes [record] as the restored [diveId]'s, merged with what the import
/// has already recorded for it, and marks the dive for sync.
Future<void> writeRestoredRemovedCylinders(
  String diveId,
  RemovedCylinders record, {
  required int now,
  AppDatabase? database,
  SyncRepository? syncRepository,
}) async {
  final db = database ?? DatabaseService.instance.database;
  await db.transaction(() async {
    final stored = await RemovedCylinders.read(db, diveId);
    final merged = RemovedCylinders.decode(
      RemovedCylinders.union(stored.encode(), record.encode()),
    );
    if (merged.encode() == stored.encode()) return;
    await merged.write(
      db,
      syncRepository ?? SyncRepository(database: db),
      diveId: diveId,
      now: now,
    );
  });
}
