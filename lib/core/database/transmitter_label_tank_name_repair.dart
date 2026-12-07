import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// Clears every cylinder name that is only the label of the transmitter
/// feeding that cylinder, and returns how many it cleared (issue #5353).
///
/// Until v427 a download, and "Apply to dives", filed a registry entry's
/// label as the name of the cylinder it matched, so a dive called one
/// cylinder "Swift GPS" on the Cylinders card and something else on the
/// profile. A label names the transmitter, not the cylinder, and neither
/// path writes it any more. What they wrote is cleared here: a name equal,
/// trimmed and ignoring case, to the label of a transmitter of the dive's
/// diver that matches the cylinder as an import matches it, by its
/// normalized serial or by its slot (dive computer and tank index).
///
/// Runs again after each inbound sync apply
/// (`SyncService._repairLegacyPeerRows`), since a peer still on an older
/// build goes on filing labels as names, and on a cylinder a change log
/// revert puts back (`ChangeLogRevertService`). The sync stamp (`hlc`,
/// `updated_at`) does not move: every device runs this same clear. The
/// column is not declared in `changeLogRewrittenColumns`: a name means
/// what it meant, and declaring it would refuse every named cylinder
/// deleted before v427.
///
/// Raw SQL, as the other ladder helpers, so it keeps compiling against any
/// later shape of the generated classes. [diveIds] scopes it to those
/// dives' cylinders.
Future<int> clearTransmitterLabelTankNames(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  final tankColumns = await tableColumnNames(db, 'dive_tanks');
  if (!tankColumns.containsAll(const {
    'id',
    'dive_id',
    'tank_name',
    'transmitter_serial',
    'computer_id',
    'source_tank_index',
  })) {
    return 0;
  }
  final transmitterColumns = await tableColumnNames(db, 'transmitters');
  if (!transmitterColumns.containsAll(const {
    'diver_id',
    'transmitter_serial',
    'dive_computer_id',
    'channel_index',
    'label',
  })) {
    return 0;
  }
  if (!(await tableColumnNames(db, 'dives')).contains('diver_id')) return 0;
  if (diveIds == null) return _clear(db, null);
  final ids = diveIds.toSet().toList();
  var cleared = 0;
  // Chunked well below SQLite's bound-variable limit: one payload can carry
  // a whole library.
  for (var i = 0; i < ids.length; i += _idChunk) {
    final end = i + _idChunk < ids.length ? i + _idChunk : ids.length;
    cleared += await _clear(db, ids.sublist(i, end));
  }
  return cleared;
}

const _idChunk = 500;

Future<int> _clear(DatabaseConnectionUser db, List<String>? ids) async {
  final scoped = ids == null
      ? ''
      : 'AND tk.dive_id IN (${List.filled(ids.length, '?').join(', ')})';
  // The join narrows to the transmitters that could be the cylinder's, by
  // serial or by slot; which of them really is, and whether the name is its
  // label, is settled below in Dart, which normalizes a serial and folds
  // case beyond ASCII as the app does everywhere else.
  final rows = await db
      .customSelect(
        'SELECT tk.id AS id, tk.tank_name AS name, '
        'tk.transmitter_serial AS tank_serial, tk.computer_id AS computer, '
        'tk.source_tank_index AS slot, t.transmitter_serial AS serial, '
        't.dive_computer_id AS entry_computer, t.channel_index AS channel, '
        't.label AS label '
        'FROM dive_tanks tk '
        'JOIN dives d ON d.id = tk.dive_id '
        'JOIN transmitters t ON t.diver_id IS d.diver_id AND ('
        'TRIM(t.transmitter_serial) = TRIM(tk.transmitter_serial) '
        'OR (t.dive_computer_id = tk.computer_id '
        'AND t.channel_index = tk.source_tank_index)) '
        "WHERE tk.tank_name IS NOT NULL AND TRIM(tk.tank_name) != '' $scoped",
        variables: [
          if (ids != null)
            for (final id in ids) Variable<String>(id),
        ],
      )
      .get();

  final clear = <String>{};
  for (final row in rows) {
    final label = _key(row.read<String>('label'));
    if (label.isEmpty || _key(row.read<String>('name')) != label) continue;
    final serial = normalizeTransmitterSerial(row.read<String?>('tank_serial'));
    final bySerial =
        serial != null &&
        serial == normalizeTransmitterSerial(row.read<String?>('serial'));
    final computer = row.read<String?>('computer');
    final slot = row.read<int?>('slot');
    final bySlot =
        computer != null &&
        slot != null &&
        computer == row.read<String?>('entry_computer') &&
        slot == row.read<int?>('channel');
    if (bySerial || bySlot) clear.add(row.read<String>('id'));
  }
  for (final id in clear) {
    await db.customUpdate(
      'UPDATE dive_tanks SET tank_name = NULL WHERE id = ?',
      variables: [Variable<String>(id)],
    );
  }
  return clear.length;
}

String _key(String text) => text.trim().toLowerCase();
