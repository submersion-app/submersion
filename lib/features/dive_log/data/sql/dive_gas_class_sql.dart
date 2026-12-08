/// The SQL twin of `DiveGasClass.of` (issue #5510): a dive's gas class from
/// its bottom gas, so Insights, the query language and the Refine chips
/// agree with the Dart rule on every dive.
library;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/sql/multi_cylinder_sac_sql.dart';

/// The tables [diveGasClassSql] reads, for a query field's re-tick.
const List<String> kDiveGasClassTables = ['dive_tanks'];

String _rolesSql(Iterable<TankRole> roles) =>
    "(${roles.map((r) => "'${r.name}'").join(', ')})";

/// Every stored role name but back gas: a row whose role is none of these
/// (NULL, empty or a newer app's) reads as back gas, as `TankRole.fromName`
/// reads it.
final String _notBackGasRolesSql = _rolesSql(
  TankRole.values.where((r) => r != TankRole.backGas),
);

/// The roles that never name an open-circuit dive.
final String _notBottomRolesSql = _rolesSql(
  TankRole.values.where((r) => !r.isBottomGas),
);

String _readsAsBackGas(String t) =>
    '($t.tank_role IS NULL OR $t.tank_role NOT IN $_notBackGasRolesSql)';

/// Whether the `dive_tanks` row [t] of the dive [dive] is bottom gas. On a
/// CCR dive only the diluent is, with an untagged cylinder read as
/// `ccrCylinderRole` reads it: the oxygen supply at 99% O2 or more, the
/// diluent otherwise.
String _bottomGas(String t, String dive) =>
    "(CASE WHEN $dive.dive_mode = 'ccr' "
    "THEN ($t.tank_role = 'diluent' "
    'OR (${_readsAsBackGas(t)} AND $t.o2_percent < 99)) '
    'ELSE ($t.tank_role IS NULL OR $t.tank_role NOT IN $_notBottomRolesSql) '
    'END)';

/// Whether the row [t] is an oxygen supply, which never names a dive.
String _oxygenSupply(String t, String dive) =>
    "($t.tank_role = 'oxygenSupply' OR ($dive.dive_mode = 'ccr' "
    'AND ${_readsAsBackGas(t)} AND $t.o2_percent >= 99))';

/// The gas class of the `dives` row aliased [dive]: `'air'`, `'nitrox'`,
/// `'trimix'` (the `DiveGasClass` names), or NULL when no cylinder can name
/// it. Reads the bottom-gas cylinders, or, when the dive has none, its other
/// breathing cylinders except an oxygen supply. Any helium is trimix; else
/// oxygen above 22% is nitrox; else air.
String diveGasClassSql(String dive) =>
    '(SELECT CASE WHEN COUNT(*) = 0 THEN NULL '
    "WHEN MAX(gc_t.he_percent) > 0 THEN 'trimix' "
    "WHEN MAX(gc_t.o2_percent) > 22 THEN 'nitrox' "
    "ELSE 'air' END "
    'FROM dive_tanks gc_t WHERE gc_t.dive_id = $dive.id '
    "AND ${breathingTankSql('gc_t')} "
    'AND CASE WHEN EXISTS (SELECT 1 FROM dive_tanks gc_b '
    'WHERE gc_b.dive_id = $dive.id '
    'AND ${_bottomGas('gc_b', dive)}) '
    "THEN ${_bottomGas('gc_t', dive)} "
    "ELSE NOT ${_oxygenSupply('gc_t', dive)} END)";
