part of 'quality_repair_executor.dart';

/// The starter-cylinder repair (issue #5798), kept beside the executor in a
/// part of its own so the executor stays within the file size limit. A part
/// shares the executor's private members.
extension StarterCylinderRepair on QualityRepairExecutor {
  /// Remove [tankId] from [diveId] while it is still the new-dive form's
  /// untouched starter cylinder that none of the dive's computers recorded,
  /// by the check's own rule, and no gas switch names it. Undo puts the
  /// exact row back. No change when the cylinder was edited, linked or
  /// removed since the scan.
  Future<RepairResult> removeStarterCylinder({
    required String diveId,
    required String tankId,
    required String findingId,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.qualityRepair,
    body: () async {
      final removed = await _db.transaction(() async {
        final dive = await _diveRepo.getDiveById(diveId);
        if (dive == null) return null;
        final unclaimed = unclaimedStarterCylinders(dive.tanks, [
          for (final tank in dive.tanks)
            if (isComputerReadCylinder(tank)) tank.gasMix,
        ], await readStarterCylinder(dive.diverId));
        if (!unclaimed.any((t) => t.id == tankId)) return null;
        final switches = await (_db.select(
          _db.gasSwitches,
        )..where((t) => t.tankId.equals(tankId))).get();
        if (switches.isNotEmpty) return null;
        final row = await (_db.select(
          _db.diveTanks,
        )..where((t) => t.id.equals(tankId))).getSingleOrNull();
        if (row == null) return null;
        await deleteStarterCylinders(_db, SyncRepository(database: _db), [
          tankId,
        ]);
        return row;
      });
      if (removed == null) return const RepairResult.noChange();
      SyncEventBus.notifyLocalChange();
      await _finish(findingId, [diveId]);
      return RepairResult.applied(() async {
        final sync = SyncRepository(database: _db);
        await _db.transaction(() async {
          await _db
              .into(_db.diveTanks)
              .insertOnConflictUpdate(
                removed
                    .toCompanion(false)
                    .copyWith(hlc: Value(await sync.issueRowClock())),
              );
          // The delete logged a tombstone; left in place it would ride the
          // next changeset beside the restored row and delete it on peers.
          await sync.removeDeletion(entityType: 'diveTanks', recordId: tankId);
          await sync.markRecordPending(
            entityType: 'diveTanks',
            recordId: tankId,
            localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
          );
        });
        SyncEventBus.notifyLocalChange();
        QualityRepairExecutor._rescan([diveId]);
      });
    },
  );
}
