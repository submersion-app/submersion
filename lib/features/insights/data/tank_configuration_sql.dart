import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:sqlite3/common.dart'
    show AllowedArgumentCount, CommonDatabase, SqliteArguments;
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/insights/domain/counted_cylinders.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration_classifier.dart';
import 'package:submersion/features/insights/domain/tank_configuration/twin_set_candidates.dart';

/// `tank_config_base(...)`: a dive's [TankBaseConfiguration] name.
const String kTankConfigBaseFunction = 'tank_config_base';

/// `tank_config_summary(...)`: a dive's base and extras from one
/// classification, each name followed by a comma (`sidemount,stages,`). The
/// first name is the base, so `,<extra>,` only ever finds an extra.
const String kTankConfigSummaryFunction = 'tank_config_summary';

/// `twin_set_candidate(tank_role, tank_name, preset_name, volume)`: 1 when a
/// `dive_tanks` row is a Back Gas cylinder the old name-and-size guess
/// counted as a twin set (issue #3374), else 0. Mirrors `isTwinSetCandidate`.
const String kTwinSetCandidateFunction = 'twin_set_candidate';

/// The tables [tankConfigBaseSql] and [tankConfigSummarySql] read besides
/// `dives`, for a query field's change ticks.
const List<String> kTankConfigurationTables = [
  'dive_tanks',
  'gas_switches',
  'dive_data_sources',
  'dive_profile_series',
  // A rebreather item's mount moves a dive to Sidemount rebreather (#5785).
  'dive_equipment',
  'equipment',
  'equipment_attributes',
];

/// A dive's [TankBaseConfiguration] name, for the dive row aliased [dive].
///
/// The classifier is Dart (regexes, matched pairs, breathed-tank logic), so
/// the chart and the dive filters reach it through a SQL function rather
/// than a translation that could drift from it (#3804).
String tankConfigBaseSql(String dive) =>
    '$kTankConfigBaseFunction(${_argumentsSql(dive)})';

/// A dive's base and extras in the form [decodeTankConfigSummary] reads. One
/// value, so a query after both classifies each dive once.
String tankConfigSummarySql(String dive) =>
    '$kTankConfigSummaryFunction(${_argumentsSql(dive)})';

/// Whether the dive row aliased [dive] has [extra].
String tankConfigHasExtraSql(String dive, TankConfigurationExtra extra) =>
    "instr(${tankConfigSummarySql(dive)}, ',${extra.name},') > 0";

/// The seven arguments both functions take: dive mode, whether a primary
/// profile exists, the primary source's id and computer, the dive's
/// cylinders and gas switches as JSON, and whether it carries a sidemount
/// rebreather. A cylinder carries its computer and parsed tank index so the
/// classifier can tell a cylinder the diver added by hand from one the
/// computer recorded (issue #5730).
String _argumentsSql(String dive) =>
    '$dive.dive_mode, '
    'EXISTS (SELECT 1 FROM dive_profile_series s '
    'WHERE s.dive_id = $dive.id AND s.is_primary = 1), '
    '(SELECT id FROM dive_data_sources '
    'WHERE dive_id = $dive.id AND is_primary = 1 LIMIT 1), '
    '(SELECT computer_id FROM dive_data_sources '
    'WHERE dive_id = $dive.id AND is_primary = 1 LIMIT 1), '
    '(SELECT json_group_array(json_array(t.id, t.tank_role, t.volume, '
    't.start_pressure, t.end_pressure, t.o2_percent, t.he_percent, '
    't.tank_order, t.tank_name, t.preset_name, t.computer_id, '
    't.shared_computer_ids, t.source_id, t.source_tank_index, '
    't.transmitter_serial)) '
    'FROM dive_tanks t WHERE t.dive_id = $dive.id), '
    '(SELECT json_group_array(json_array(g.tank_id, g.timestamp)) '
    'FROM gas_switches g WHERE g.dive_id = $dive.id), '
    '${_sidemountRebreatherSql(dive)}';

/// 1 when the dive row aliased [dive] carries a rebreather worn in sidemount,
/// else 0: a SQL copy of `isSidemountRebreather` (issue #5785), built from
/// its constants. Like the dive's figure (the roots of `GearTree.build`), it
/// reads an item linked at the top level, or as a part whose assembly is not
/// on the dive (promoted), never a part drawn as its assembly; the catalog's
/// attribute counts, a custom one does not.
///
/// One case is left out on purpose: links that name each other in a loop,
/// which only corrupt data holds. GearTree promotes the first loop member in
/// the order the figure lists the gear, and that order follows the diver's
/// gear arrangement setting, which SQL cannot see; here no loop member
/// counts.
String _sidemountRebreatherSql(String dive) =>
    'EXISTS (SELECT 1 FROM dive_equipment de '
    'JOIN equipment e ON e.id = de.equipment_id '
    'JOIN equipment_attributes a ON a.equipment_id = e.id '
    'WHERE de.dive_id = $dive.id '
    'AND (de.via_equipment_id IS NULL '
    'OR de.via_equipment_id = de.equipment_id '
    'OR NOT EXISTS (SELECT 1 FROM dive_equipment p '
    'WHERE p.dive_id = de.dive_id '
    'AND p.equipment_id = de.via_equipment_id)) '
    "AND e.type = '${EquipmentType.rebreather.name}' "
    "AND a.attr_key = '${EquipmentAttrKeys.mountConfiguration}' "
    'AND a.is_custom = 0 '
    "AND a.value_text = '$kSidemountMountChoice')";

/// Registers the classifier's functions on [db].
void registerTankConfigurationFunctions(CommonDatabase db) {
  db.createFunction(
    functionName: kTankConfigBaseFunction,
    function: (arguments) => _classify(arguments).base.name,
    argumentCount: const AllowedArgumentCount(7),
    deterministic: true,
  );
  db.createFunction(
    functionName: kTankConfigSummaryFunction,
    function: (arguments) => _encodeSummary(_classify(arguments)),
    argumentCount: const AllowedArgumentCount(7),
    deterministic: true,
  );
  db.createFunction(
    functionName: kTwinSetCandidateFunction,
    function: (arguments) => _isTwinSetCandidate(arguments) ? 1 : 0,
    argumentCount: const AllowedArgumentCount(4),
    deterministic: true,
  );
}

bool _isTwinSetCandidate(SqliteArguments arguments) => isTwinSetCandidate(
  domain.DiveTank(
    id: '',
    role: _tankRolesByName[arguments[0]] ?? TankRole.backGas,
    name: arguments[1] as String?,
    presetName: arguments[2] as String?,
    volume: _double(arguments[3]),
  ),
);

String _encodeSummary(TankConfigurationResult result) => [
  result.base.name,
  for (final extra in result.extras) extra.name,
  '',
].join(',');

/// The base and extras a [tankConfigSummarySql] value names.
TankConfigurationResult decodeTankConfigSummary(String value) {
  final names = value.split(',');
  return (
    base: TankBaseConfiguration.values.byName(names.first),
    extras: {
      for (final name in names.skip(1))
        if (name.isNotEmpty) TankConfigurationExtra.values.byName(name),
    },
  );
}

TankConfigurationResult _classify(SqliteArguments arguments) {
  final diveMode = _diveModesByName[arguments[0]] ?? DiveMode.oc;
  final all = _decodeTanks(arguments[4] as String);
  final counted = countedCylinderIds(
    all,
    primarySourceId: arguments[2] as String?,
    primaryComputerId: arguments[3] as String?,
    rebreather: diveMode == DiveMode.ccr || diveMode == DiveMode.scr,
  );
  return classifyTankConfiguration(
    TankConfigurationDive(
      diveMode: diveMode,
      tanks: [
        for (final t in all)
          if (counted.contains(t.id)) t,
      ],
      gasSwitches: _decodeSwitches(arguments[5] as String),
      hasProfile: arguments[1] == 1,
      hasSidemountRebreather: arguments[6] == 1,
    ),
  );
}

/// The cylinders in a dive's JSON, in `tank_order`. The order matters: the
/// first back gas is the starting gas when no switch says otherwise.
List<domain.DiveTank> _decodeTanks(String json) => [
  for (final row in (jsonDecode(json) as List).cast<List<Object?>>())
    domain.DiveTank(
      id: row[0]! as String,
      role: _tankRolesByName[row[1]] ?? TankRole.backGas,
      volume: _double(row[2]),
      startPressure: _double(row[3]),
      endPressure: _double(row[4]),
      gasMix: domain.GasMix(
        o2: _double(row[5]) ?? 21.0,
        he: _double(row[6]) ?? 0,
      ),
      order: _int(row[7]),
      name: row[8] as String?,
      presetName: row[9] as String?,
      computerId: row[10] as String?,
      sharedComputerIds: decodeSharedComputerIds(row[11] as String?),
      sourceId: row[12] as String?,
      sourceTankIndex: row[13] is num ? (row[13]! as num).toInt() : null,
      // Two transmitters are two cylinders to countedCylinderIds (#5810).
      transmitterSerial: row[14] as String?,
    ),
].sorted((a, b) => a.order.compareTo(b.order));

List<({String tankId, int timestamp})> _decodeSwitches(String json) => [
  for (final row in (jsonDecode(json) as List).cast<List<Object?>>())
    (tankId: row[0]! as String, timestamp: _int(row[1])),
];

/// A stored number, whichever way SQLite kept it: JSON hands back a whole
/// number in a REAL column as an int, and column affinity lets a value that
/// is not a number through. A throw here would fail the whole query, so what
/// cannot be read counts as not recorded, and the columns' defaults stand in.
double? _double(Object? value) => value is num ? value.toDouble() : null;

int _int(Object? value) => value is num ? value.toInt() : 0;

/// Stored roles by name, built once. A name this build does not know (a
/// newer peer's role) reads as back gas, the column's default.
final Map<String, TankRole> _tankRolesByName = TankRole.values.asNameMap();

/// Stored dive modes by name, built once. An unknown name reads as open
/// circuit, the column's default.
final Map<String, DiveMode> _diveModesByName = DiveMode.values.asNameMap();
