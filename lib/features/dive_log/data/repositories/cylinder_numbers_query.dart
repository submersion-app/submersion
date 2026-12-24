import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';

/// Each cylinder's number as the dive page shows it, from 1, by tank id:
/// its place in gas order (issue #5806). [rows] are all of one dive's
/// cylinders, by `tank_order` and then by when each was stored, which two
/// cylinders at one order can only be told apart by.
Map<String, int> cylinderNumbersOf(Iterable<DiveTank> rows) => _numbered([
  for (final row in rows)
    (
      id: row.id,
      role: row.tankRole,
      o2: row.o2Percent,
      he: row.hePercent,
      order: row.tankOrder,
    ),
]);

/// [cylinderNumbersOf] for every cylinder of the dives in [diveIds], read in
/// one statement with one variable however many dives there are.
Future<Map<String, int>> cylinderNumbersOfDives(
  AppDatabase db,
  Iterable<String> diveIds,
) async {
  final ids = diveIds.toSet().toList();
  if (ids.isEmpty) return const {};
  final rows = await db
      .customSelect(
        'SELECT id, dive_id, tank_role, o2_percent, he_percent, tank_order '
        'FROM dive_tanks '
        'WHERE dive_id IN (SELECT value FROM json_each(?1)) '
        'ORDER BY tank_order, rowid',
        variables: [Variable.withString(jsonEncode(ids))],
        readsFrom: {db.diveTanks},
      )
      .get();
  final byDive = <String, List<_CylinderRow>>{};
  for (final r in rows) {
    (byDive[r.read<String>('dive_id')] ??= []).add((
      id: r.read<String>('id'),
      role: r.read<String>('tank_role'),
      o2: r.read<double>('o2_percent'),
      he: r.read<double>('he_percent'),
      order: r.read<int>('tank_order'),
    ));
  }
  return {for (final dive in byDive.values) ..._numbered(dive)};
}

typedef _CylinderRow = ({
  String id,
  String role,
  double o2,
  double he,
  int order,
});

Map<String, int> _numbered(List<_CylinderRow> rows) {
  final roles = TankRole.values.asNameMap();
  final sorted = sortedByGas(
    rows,
    (row) => (
      // An unknown role reads as back gas, as the dive repository reads it.
      role: roles[row.role] ?? TankRole.backGas,
      o2: row.o2,
      he: row.he,
      order: row.order,
    ),
  );
  return {for (final (i, row) in sorted.indexed) row.id: i + 1};
}
