import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';

/// The two columns that name computers inside a list, where no foreign key
/// and no update by computer reaches them: the computers that share a
/// cylinder (`dive_tanks.shared_computer_ids`), and the ones whose cylinders
/// were removed from a dive (`dives.removed_cylinders`).

/// The dives that name one of [computerIds] in either list.
Future<Set<String>> divesListingComputers(
  AppDatabase db,
  Iterable<String> computerIds,
) async => {
  for (final tank in await _tanksSharedBy(db, computerIds)) tank.diveId,
  ...(await _removalsOf(db, computerIds)).keys,
};

/// Replaces each of [fromIds] by [toId] in both lists, once the cylinders
/// themselves have moved to it. The cylinders take [rowClock]; the dives are
/// the caller's to mark for sync, at [now].
Future<void> repointListedComputers(
  AppDatabase db,
  Iterable<String> fromIds,
  String toId, {
  required String? rowClock,
  required int now,
}) async {
  final from = fromIds.toSet();
  // Few values repeat over many cylinders, so one update serves them all.
  final tankIdsByValue = <String, List<String>>{};
  for (final tank in await _tanksSharedBy(db, from)) {
    final value = encodeSharedComputerIds(
      {
        for (final id in decodeSharedComputerIds(tank.sharedComputerIds)!)
          from.contains(id) ? toId : id,
      }.where((id) => id != tank.computerId),
    )!;
    (tankIdsByValue[value] ??= []).add(tank.id);
  }
  for (final MapEntry(key: value, value: tankIds) in tankIdsByValue.entries) {
    for (final chunk in seriesIdChunks(tankIds)) {
      await (db.update(db.diveTanks)..where((t) => t.id.isIn(chunk))).write(
        DiveTanksCompanion(
          sharedComputerIds: Value(value),
          hlc: Value(rowClock),
        ),
      );
    }
  }
  for (final MapEntry(key: diveId, value: record) in (await _removalsOf(
    db,
    from,
  )).entries) {
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(
        removedCylinders: Value(record.withComputer(from, toId).encode()),
        updatedAt: Value(now),
      ),
    );
  }
}

/// The cylinders that list one of [computerIds] as sharing them.
Future<List<DiveTank>> _tanksSharedBy(
  AppDatabase db,
  Iterable<String> computerIds,
) async {
  final ids = computerIds.toSet();
  final rows = await (db.select(
    db.diveTanks,
  )..where((t) => _mentionsAny(t.sharedComputerIds, ids))).get();
  return [
    for (final row in rows)
      if (decodeSharedComputerIds(row.sharedComputerIds)?.any(ids.contains) ??
          false)
        row,
  ];
}

/// Dive id to its record of removed cylinders, where that holds one of a
/// computer in [computerIds].
Future<Map<String, RemovedCylinders>> _removalsOf(
  AppDatabase db,
  Iterable<String> computerIds,
) async {
  final ids = computerIds.toSet();
  final rows =
      await (db.selectOnly(db.dives)
            ..addColumns([db.dives.id, db.dives.removedCylinders])
            ..where(_mentionsAny(db.dives.removedCylinders, ids)))
          .get();
  final byDive = {
    for (final row in rows)
      row.read(db.dives.id)!: RemovedCylinders.decode(
        row.read(db.dives.removedCylinders),
      ),
  };
  return {
    for (final MapEntry(key: diveId, value: record) in byDive.entries)
      if (record.removed.any((c) => ids.contains(c.computerId))) diveId: record,
  };
}

/// Whether the text of [column] holds one of [ids] at all: a first cut, so
/// only rows that may name one are read and decoded.
Expression<bool> _mentionsAny(Expression<String> column, Set<String> ids) =>
    Expression.or([for (final id in ids) column.contains(id)]);
