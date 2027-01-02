import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/change_log/record_edit_label.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// The diver's registry entry for cylinder `t`, found as a download finds it
/// (`applyTransmitterRegistry`): by its transmitter's serial, or by the
/// channel it came in on, of the computer its source names.
final String cylinderRegistryEntrySql =
    'FROM transmitters x '
    'JOIN dives d ON d.id = t.dive_id '
    'LEFT JOIN cylinder_config_items i '
    'ON i.transmitter_equipment_id = x.transmitter_equipment_id '
    'WHERE ((x.dive_computer_id = COALESCE((SELECT s.computer_id '
    'FROM dive_data_sources s WHERE s.id = t.source_id), '
    't.computer_id, d.computer_id) '
    'AND x.channel_index = t.source_tank_index) '
    "OR NULLIF(${canonicalTransmitterSerialSql('x.transmitter_serial')}, '') "
    '= ${canonicalTransmitterSerialSql('t.transmitter_serial')})';

/// The start of the label a save on the dive page is logged under.
const _divePageLabel = '${RecordEditLabel.prefix}:dives:';

/// Whether change `f` of event `e`, in operation `o`, is the diver's.
///
/// A save on the dive page, a bulk edit and the dive table are, and so is
/// what a connected agent wrote, whose label is its own text. Every other
/// label is a job that rewrites cylinders by itself.
///
/// A change no operation claims is the diver's, as the log itself reads it,
/// and one a sync brought is taken for it where nothing else tells: the
/// working pressure, material and preset never get a hand-set mark. Neither
/// counts where cylinder `t` holds just what its registry entry says, which
/// applying a transmitter's setup to existing dives writes unclaimed.
final String _isDiversChange =
    "(o.source = '${ChangeLogSource.agent.name}' "
    "OR (o.source = '${ChangeLogSource.manual.name}' "
    "AND (o.label IS NULL OR o.label IN ('${ChangeLogLabels.bulkEdit}', "
    "'${ChangeLogLabels.tableEditor}') "
    'OR substr(o.label, 1, ${_divePageLabel.length}) '
    "= '$_divePageLabel')) "
    "OR ((o.id IS NULL OR (o.source = '${ChangeLogSource.sync.name}' "
    "AND f.column_name IN ('working_pressure', 'tank_material', "
    "'preset_name'))) "
    'AND NOT EXISTS (SELECT 1 $cylinderRegistryEntrySql '
    'AND CASE f.column_name '
    "WHEN 'volume' THEN x.volume_l = t.volume "
    "WHEN 'working_pressure' "
    'THEN x.working_pressure_bar = t.working_pressure '
    "WHEN 'tank_material' THEN x.tank_material = t.tank_material "
    "WHEN 'preset_name' THEN x.preset_name = t.preset_name "
    "WHEN 'tank_role' THEN x.tank_role = t.tank_role END)))";

/// Every id the log may hold the changes of cylinder `tank_id` under: its
/// own, and those of the cylinders it was copied from, one merge after the
/// other. Binds the cylinders as one JSON list.
///
/// A merge adds the copy and deletes the original in one operation. Nothing
/// names the original on the copy, so it is any cylinder deleted there that
/// had the copy's source index, which no merge changes. Two computers' have
/// the same one where both were merged at once: an edit to either then counts
/// for both, which only keeps a cylinder.
///
/// CROSS JOIN, here and in the query that reads it, keeps SQLite to the order
/// written. Left to choose, it starts from every cylinder event in the log
/// and takes minutes on a large one.
const _loggedIds =
    'WITH RECURSIVE logged(tank_id, logged_id) AS ('
    'SELECT value, value FROM json_each(?1) '
    'UNION '
    'SELECT l.tank_id, was.record_id FROM logged l '
    'CROSS JOIN dive_tanks t ON t.id = l.tank_id '
    "CROSS JOIN change_log_events copy ON copy.table_name = 'dive_tanks' "
    "AND copy.record_id = l.logged_id AND copy.action = 'I' "
    'CROSS JOIN change_log_operations o ON o.id = copy.operation_id '
    "AND o.label = '${ChangeLogLabels.merge}' "
    'CROSS JOIN change_log_events was ON was.operation_id = copy.operation_id '
    "AND was.table_name = 'dive_tanks' AND was.action = 'D' "
    'LEFT JOIN change_log_fields k ON k.event_id = was.id '
    "AND k.column_name = 'source_tank_index' "
    'WHERE k.old_value IS t.source_tank_index)';

/// Which of [tankIds] the diver changed the size, mix or role of, read off
/// the change log: a cylinder edited before hand-set marks existed has none,
/// and its working pressure, material and preset never get one. An edit made
/// before a merge counts for the copy the merge made.
Future<Set<String>> cylindersEditedInLog(
  AppDatabase db,
  Iterable<String> tankIds,
) async {
  final rows = await db
      .customSelect(
        '$_loggedIds '
        'SELECT DISTINCT t.id FROM logged l '
        'CROSS JOIN dive_tanks t ON t.id = l.tank_id '
        "CROSS JOIN change_log_events e ON e.table_name = 'dive_tanks' "
        "AND e.record_id = l.logged_id AND e.action = 'U' "
        'CROSS JOIN change_log_fields f ON f.event_id = e.id '
        'LEFT JOIN change_log_operations o ON o.id = e.operation_id '
        "WHERE f.column_name IN ('o2_percent', 'he_percent', 'volume', "
        "'working_pressure', 'tank_material', 'preset_name', 'tank_role') "
        'AND ($_isDiversChange)',
        variables: [Variable.withString(jsonEncode(tankIds.toList()))],
      )
      .get();
  return {for (final row in rows) row.read<String>('id')};
}
