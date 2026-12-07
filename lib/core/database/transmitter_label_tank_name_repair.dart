import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// Clears every cylinder name that is only the label of the transmitter
/// feeding that cylinder, and returns how many it cleared (issue #5353).
///
/// Until v428 a download, and "Apply to dives", filed a registry entry's
/// label as the name of the cylinder it matched, so a dive called one
/// cylinder "Swift GPS" on the Cylinders card and something else on the
/// profile. A label names the transmitter, not the cylinder, and neither
/// path writes it any more. What they wrote is cleared here: a name equal,
/// trimmed and ignoring case, to the label of the registry entry an import
/// would have taken for the cylinder ([_Registry.match], as
/// `TransmitterMatcher` matches): one of the dive's diver, configured, by
/// the cylinder's normalized serial first and its slot (dive computer and
/// tank index) only when the serial finds none, the most recently updated
/// winning where two share a key. A name equal to any other entry's label
/// was never filed by either path, so it is the diver's and is kept.
///
/// Runs again after each inbound sync apply
/// (`SyncService._repairLegacyPeerRows`), since a peer still on an older
/// build goes on filing labels as names, and on a cylinder a change log
/// revert puts back (`ChangeLogRevertService`). The sync stamp (`hlc`,
/// `updated_at`) does not move: every device runs this same clear. The
/// column is not declared in `changeLogRewrittenColumns`: a name means
/// what it meant, and declaring it would refuse every named cylinder
/// deleted before v428.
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
  if (!(await tableColumnNames(db, 'dives')).contains('diver_id')) return 0;
  final registries = await _registries(db);
  if (registries.isEmpty) return 0;
  if (diveIds == null) return _clear(db, registries, null);
  final ids = diveIds.toSet().toList();
  var cleared = 0;
  // Chunked well below SQLite's bound-variable limit: one payload can carry
  // a whole library.
  for (var i = 0; i < ids.length; i += _idChunk) {
    final end = i + _idChunk < ids.length ? i + _idChunk : ids.length;
    cleared += await _clear(db, registries, ids.sublist(i, end));
  }
  return cleared;
}

const _idChunk = 500;

/// Each diver's configured registry entries, indexed as an import indexes
/// them; empty when the database holds no registry.
Future<Map<String?, _Registry>> _registries(DatabaseConnectionUser db) async {
  final columns = await tableColumnNames(db, 'transmitters');
  if (!columns.containsAll(const {
    'id',
    'diver_id',
    'transmitter_serial',
    'dive_computer_id',
    'channel_index',
    'label',
    'updated_at',
  })) {
    return const {};
  }
  // A registry from before v316 holds only configured entries.
  final configured = columns.contains('is_configured')
      ? 'WHERE is_configured = 1 '
      : '';
  // Ascending, the id breaking a tie, so the last write wins a shared key
  // as it does in TransmitterMatcher.fromEntries.
  final rows = await db
      .customSelect(
        'SELECT diver_id, transmitter_serial, dive_computer_id, '
        'channel_index, label FROM transmitters $configured'
        'ORDER BY updated_at, id',
      )
      .get();
  final registries = <String?, _Registry>{};
  for (final row in rows) {
    final registry = registries.putIfAbsent(
      row.read<String?>('diver_id'),
      _Registry.new,
    );
    final label = row.read<String>('label');
    final serial = normalizeTransmitterSerial(
      row.read<String?>('transmitter_serial'),
    );
    if (serial != null) registry.bySerial[serial] = label;
    final computer = row.read<String?>('dive_computer_id');
    final channel = row.read<int?>('channel_index');
    if (computer != null && channel != null) {
      registry.byChannel[(computer, channel)] = label;
    }
  }
  return registries;
}

Future<int> _clear(
  DatabaseConnectionUser db,
  Map<String?, _Registry> registries,
  List<String>? ids,
) async {
  final scoped = ids == null
      ? ''
      : 'AND tk.dive_id IN (${List.filled(ids.length, '?').join(', ')})';
  final rows = await db
      .customSelect(
        'SELECT tk.id AS id, tk.tank_name AS name, '
        'tk.transmitter_serial AS serial, tk.computer_id AS computer, '
        'tk.source_tank_index AS slot, d.diver_id AS diver '
        'FROM dive_tanks tk JOIN dives d ON d.id = tk.dive_id '
        "WHERE tk.tank_name IS NOT NULL AND TRIM(tk.tank_name) != '' "
        'AND (tk.transmitter_serial IS NOT NULL OR tk.computer_id IS NOT NULL) '
        '$scoped',
        variables: [
          if (ids != null)
            for (final id in ids) Variable<String>(id),
        ],
      )
      .get();

  var cleared = 0;
  for (final row in rows) {
    final label = registries[row.read<String?>('diver')]?.match(
      serial: row.read<String?>('serial'),
      computer: row.read<String?>('computer'),
      slot: row.read<int?>('slot'),
    );
    if (label == null) continue;
    final key = _key(label);
    if (key.isEmpty || _key(row.read<String>('name')) != key) continue;
    await db.customUpdate(
      'UPDATE dive_tanks SET tank_name = NULL WHERE id = ?',
      variables: [Variable<String>(row.read<String>('id'))],
    );
    cleared++;
  }
  return cleared;
}

/// One diver's configured registry entries' labels, by normalized serial
/// and by (dive computer, channel index).
class _Registry {
  final bySerial = <String, String>{};
  final byChannel = <(String, int), String>{};

  /// The label of the entry an import takes for a cylinder: by [serial]
  /// first, then by its [computer] and [slot], as `TransmitterMatcher.match`
  /// does; null when none matches.
  String? match({String? serial, String? computer, int? slot}) {
    final normalized = normalizeTransmitterSerial(serial);
    if (normalized != null) {
      final hit = bySerial[normalized];
      if (hit != null) return hit;
    }
    if (computer == null || slot == null) return null;
    return byChannel[(computer, slot)];
  }
}

String _key(String text) => text.trim().toLowerCase();
