part of 'quality_repair_executor.dart';

/// The copied-series repair (issue #5608), kept beside the executor in a
/// part of its own so the executor stays within the file size limit. A part
/// shares the executor's private members.
extension CopiedSeriesRepair on QualityRepairExecutor {
  /// Delete the series on [tankId] that copy [copyOfTankId]'s (issue
  /// #5608), by the twin check's rule; a series of its own on [tankId]
  /// stays. Undo restores the exact rows. No change when no series on the
  /// cylinder is a copy any more.
  Future<RepairResult> removeCopiedPressureSeries({
    required String diveId,
    required String tankId,
    required String copyOfTankId,
    required String findingId,
  }) async {
    // Readings the scan reads, so the repair agrees with the finding: a
    // non-finite one is dropped there too.
    List<QualityPressureSample> readings(
      Iterable<({int timestamp, double pressure})> points,
    ) => [
      for (final p in points)
        if (p.pressure.isFinite)
          QualityPressureSample(t: p.timestamp, bar: p.pressure),
    ];
    final removed = await _db.transaction(() async {
      // The finding was written for two cylinders the copy rule told apart;
      // a tank edited or removed since the scan may no longer be one, and
      // a near-identical series on it may then be its own.
      final tanks = {
        for (final t
            in await (_db.select(_db.diveTanks)..where(
                  (t) =>
                      t.diveId.equals(diveId) &
                      t.id.isIn([tankId, copyOfTankId]),
                ))
                .get())
          t.id: t,
      };
      final target = tanks[tankId];
      final source = tanks[copyOfTankId];
      if (target == null ||
          source == null ||
          !TankAssignmentDetector.holdsCopiedSeries(
            computerIdA: target.computerId,
            computerIdB: source.computerId,
            serialA: target.transmitterSerial,
            serialB: source.transmitterSerial,
            mixA: domain.GasMix(o2: target.o2Percent, he: target.hePercent),
            mixB: domain.GasMix(o2: source.o2Percent, he: source.hePercent),
            // Parsed as the detector reads them: a role this build does
            // not know is back gas there too.
            roleA: TankRole.fromName(target.tankRole),
            roleB: TankRole.fromName(source.tankRole),
            roleFromNameA:
                target.roleSource == TankRoleSource.transmitterName.name,
            roleFromNameB:
                source.roleSource == TankRoleSource.transmitterName.name,
          )) {
        return const <TankPressureSeriesRow>[];
      }
      // The source cylinder as the scan merged it, and each of its series
      // on its own: the copy may repeat a source the merge passed over.
      final merged = readings([
        for (final p in await _tankRepo.getPressuresForTank(
          diveId,
          copyOfTankId,
        ))
          (timestamp: p.timestamp, pressure: p.pressure),
      ]);
      return _tankRepo.removeTankSeries(
        diveId,
        tankId,
        only: (series, diveSeries) {
          final candidate = readings([
            for (final s in series.samples)
              (timestamp: s.timestamp, pressure: s.pressure),
          ]);
          return [
            merged,
            for (final other in diveSeries)
              if (other.tankId == copyOfTankId)
                readings([
                  for (final s in other.samples)
                    (timestamp: s.timestamp, pressure: s.pressure),
                ]),
          ].any(
            (o) => TankAssignmentDetector.isRemovableCopy(
              candidate,
              o,
              serial: target.transmitterSerial,
              otherSerial: source.transmitterSerial,
            ),
          );
        },
      );
    });
    if (removed.isEmpty) return const RepairResult.noChange();
    SyncEventBus.notifyLocalChange();
    await _finish(findingId, [diveId]);
    return RepairResult.applied(() async {
      await _db.transaction(
        () => _tankRepo.restoreTankSeriesRows(diveId, removed),
      );
      SyncEventBus.notifyLocalChange();
      QualityRepairExecutor._rescan([diveId]);
    });
  }
}
