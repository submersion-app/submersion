import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// The schema whose rung clears filed labels, and from which no build files
/// a transmitter's label as a cylinder name.
const transmitterLabelClearSchemaVersion = 430;

/// Clears every cylinder name that is only the label of the transmitter
/// feeding that cylinder, and returns how many it cleared (issue #5353).
///
/// Until v430 a download, and "Apply to dives", filed a registry entry's
/// label as the name of the cylinder it matched, so a dive called one
/// cylinder "Swift GPS" on the Cylinders card and something else on the
/// profile. A label names the transmitter, not the cylinder, and neither
/// path writes it any more. What they wrote is cleared here: a name equal,
/// trimmed and ignoring case, to the label of the registry entry an import
/// would have taken for the cylinder ([_Registry.match], as
/// `TransmitterMatcher` matches): one of the dive's own diver (for a dive
/// with none, one that names no diver either, as "Apply to dives" reads
/// them; never another diver's), placed on a configuration's cylinder
/// first, then configured, by the cylinder's normalized serial first and
/// its slot (dive computer and tank index) only when the serial finds
/// none, the most recently updated winning where two share a key. A name
/// equal to any other entry's label was never filed by either path, so it
/// is the diver's and is kept. So is one equal to the label of a
/// configuration cylinder a placed transmitter sits on, which an import
/// files since issue #5323.
///
/// Runs again after each inbound sync apply
/// (`SyncService._repairLegacyPeerRows`), since a peer still on an older
/// build goes on filing labels as names, and on a cylinder a change log
/// revert puts back (`ChangeLogRevertService`). The sync stamp (`hlc`,
/// `updated_at`) does not move: every device runs this same clear. The
/// column is not declared in `changeLogRewrittenColumns`: a name means
/// what it meant, and declaring it would refuse every named cylinder
/// deleted before v430.
///
/// Raw SQL, as the other ladder helpers, so it keeps compiling against any
/// later shape of the generated classes. [diveIds] scopes it to those
/// dives' cylinders; [tankIds], when given, to those cylinders alone. With
/// [writerSchemas] (each device's schema, by id), a cylinder last written
/// by a build at or past [transmitterLabelClearSchemaVersion] is kept: that
/// build files no label, so a name it wrote is one the diver chose, even
/// one equal to the label.
Future<int> clearTransmitterLabelTankNames(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
  Iterable<String>? tankIds,
  Map<String, int>? writerSchemas,
}) async {
  final tankColumns = await tableColumnNames(db, 'dive_tanks');
  if (!tankColumns.containsAll(const {
    'id',
    'dive_id',
    'tank_name',
    'transmitter_serial',
    'computer_id',
    'source_tank_index',
    'hlc',
  })) {
    return 0;
  }
  if (!(await tableColumnNames(db, 'dives')).contains('diver_id')) return 0;
  final registries = await _registries(db);
  if (registries.isEmpty) return 0;
  final scope = (registries: registries, writerSchemas: writerSchemas);
  // The narrowest key given: the cylinders themselves, else their dives.
  final (column, keys) = tankIds != null
      ? ('id', tankIds)
      : diveIds != null
      ? ('dive_id', diveIds)
      : ('', null);
  if (keys == null) return _clear(db, scope, null);
  final ids = keys.toSet().toList();
  var cleared = 0;
  // Chunked well below SQLite's bound-variable limit: one payload can carry
  // a whole library.
  for (var i = 0; i < ids.length; i += _idChunk) {
    final end = i + _idChunk < ids.length ? i + _idChunk : ids.length;
    cleared += await _clear(db, scope, (
      column: column,
      ids: ids.sublist(i, end),
    ));
  }
  return cleared;
}

/// The name each of [tankIds] holds now: null for a cylinder with none, or
/// one not stored. Read before and after a sync apply, so the label clear
/// reads only the names it changed ([renamedTankIds]).
Future<Map<String, String?>> tankNamesOf(
  DatabaseConnectionUser db,
  Iterable<String> tankIds,
) async {
  final ids = tankIds.toSet().toList();
  final names = <String, String?>{for (final id in ids) id: null};
  for (var i = 0; i < ids.length; i += _idChunk) {
    final chunk = ids.sublist(
      i,
      i + _idChunk < ids.length ? i + _idChunk : ids.length,
    );
    final rows = await db
        .customSelect(
          'SELECT id, tank_name FROM dive_tanks WHERE id IN '
          '(${List.filled(chunk.length, '?').join(', ')})',
          variables: [for (final id in chunk) Variable<String>(id)],
        )
        .get();
    for (final row in rows) {
      names[row.read<String>('id')] = row.read<String?>('tank_name');
    }
  }
  return names;
}

/// Every named cylinder's name, by id: what a base file or an adopted
/// library may overwrite, read before it is applied ([renamedTankIds]).
Future<Map<String, String?>> namedTanksOf(DatabaseConnectionUser db) async {
  if (!(await tableColumnNames(db, 'dive_tanks')).contains('tank_name')) {
    return const {};
  }
  final rows = await db
      .customSelect(
        'SELECT id, tank_name FROM dive_tanks '
        "WHERE tank_name IS NOT NULL AND TRIM(tank_name) != ''",
      )
      .get();
  return {
    for (final row in rows)
      row.read<String>('id'): row.read<String?>('tank_name'),
  };
}

/// The cylinders that now hold a name they did not hold in [before]: of
/// [before]'s cylinders ([tankNamesOf]), or of every named cylinder when
/// [before] covers them all ([namedTanksOf], [coversAll]), so a cylinder
/// a base file added counts too.
Future<Set<String>> renamedTankIds(
  DatabaseConnectionUser db,
  Map<String, String?> before, {
  bool coversAll = false,
}) async {
  if (!coversAll && before.isEmpty) return const {};
  final after = coversAll
      ? await namedTanksOf(db)
      : await tankNamesOf(db, before.keys);
  return {
    for (final MapEntry(key: id, value: name) in after.entries)
      if (name != null && name.trim().isNotEmpty && name != before[id]) id,
  };
}

const _idChunk = 500;

/// Each diver's registry entries, indexed as an import indexes them, by the
/// entries' diver (null for those naming none); empty when the database
/// holds no registry.
typedef _Registries = Map<String?, _Registry>;

/// What [_clear] matches against, and which writers it trusts.
typedef _Scope = ({_Registries registries, Map<String, int>? writerSchemas});

Future<_Registries> _registries(DatabaseConnectionUser db) async {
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
    return const <String?, _Registry>{};
  }
  // A registry from before v316 holds only configured entries, and one
  // from before configurations named transmitters places none.
  final configured = columns.contains('is_configured') ? 'is_configured' : '1';
  final gear = columns.contains('transmitter_equipment_id')
      ? 'transmitter_equipment_id'
      : 'NULL';
  final placed = await _placedTransmitters(db);
  // Ascending, the id breaking a tie, so the last write wins a shared key
  // as it does in TransmitterMatcher.fromEntries.
  final rows = await db
      .customSelect(
        'SELECT diver_id, transmitter_serial, dive_computer_id, '
        'channel_index, label, $configured AS configured, $gear AS gear '
        'FROM transmitters ORDER BY updated_at, id',
      )
      .get();
  final byDiver = <String?, _Registry>{};
  for (final row in rows) {
    final diver = row.read<String?>('diver_id');
    final label = row.read<String>('label');
    final serial = normalizeTransmitterSerial(
      row.read<String?>('transmitter_serial'),
    );
    final computer = row.read<String?>('dive_computer_id');
    final channel = row.read<int?>('channel_index');
    final slot = computer != null && channel != null
        ? (computer, channel)
        : null;
    final isConfigured = row.read<int>('configured') != 0;
    final item = row.read<String?>('gear');
    final registry = byDiver.putIfAbsent(diver, _Registry.new);
    // A transmitter on a configuration's cylinder gives the cylinder that
    // cylinder's label, never its own, configured or not. Its own label is
    // still one a fixed fill may have filed before it was placed.
    final cylinderLabels = item == null ? null : placed[diver]?[item];
    if (cylinderLabels != null) {
      final hit = (label: label, keep: cylinderLabels);
      if (serial != null) registry.placedSerials[serial] = hit;
      if (slot != null) registry.placedSlots[slot] = hit;
      continue;
    }
    if (!isConfigured) continue;
    if (serial != null) registry.bySerial[serial] = label;
    if (slot != null) registry.byChannel[slot] = label;
  }
  // A key the diver moved from a fixed entry to a placed one belongs to the
  // placed one.
  for (final registry in byDiver.values) {
    registry.bySerial.removeWhere(
      (key, _) => registry.placedSerials.containsKey(key),
    );
    registry.byChannel.removeWhere(
      (key, _) => registry.placedSlots.containsKey(key),
    );
  }
  return byDiver;
}

/// The Transmitter gear items each diver's configurations put on a
/// cylinder (issue #5323), by the configuration's diver, each with the
/// labels (keyed as [_key]) of the cylinders it sits on: the names an
/// import files for it.
Future<Map<String?, Map<String, Set<String>>>> _placedTransmitters(
  DatabaseConnectionUser db,
) async {
  final items = await tableColumnNames(db, 'cylinder_config_items');
  final configs = await tableColumnNames(db, 'cylinder_configs');
  if (!items.containsAll(const {
        'config_id',
        'transmitter_equipment_id',
        'label',
      }) ||
      !configs.containsAll(const {'id', 'diver_id'})) {
    return const <String?, Map<String, Set<String>>>{};
  }
  final rows = await db
      .customSelect(
        'SELECT c.diver_id AS diver, i.transmitter_equipment_id AS item, '
        'i.label AS label FROM cylinder_config_items i '
        'JOIN cylinder_configs c ON c.id = i.config_id '
        'WHERE i.transmitter_equipment_id IS NOT NULL',
      )
      .get();
  final byDiver = <String?, Map<String, Set<String>>>{};
  for (final row in rows) {
    final labels = byDiver
        .putIfAbsent(row.read<String?>('diver'), () => {})
        .putIfAbsent(row.read<String>('item'), () => {});
    final label = row.read<String?>('label');
    if (label != null && label.trim().isNotEmpty) labels.add(_key(label));
  }
  return byDiver;
}

Future<int> _clear(
  DatabaseConnectionUser db,
  _Scope scope,
  ({String column, List<String> ids})? filter,
) async {
  final writerSchemas = scope.writerSchemas;
  final ids = filter?.ids;
  final scoped = filter == null
      ? ''
      : 'AND tk.${filter.column} IN '
            '(${List.filled(filter.ids.length, '?').join(', ')})';
  final rows = await db
      .customSelect(
        'SELECT tk.id AS id, tk.tank_name AS name, '
        'tk.transmitter_serial AS serial, tk.computer_id AS computer, '
        'tk.source_tank_index AS slot, tk.hlc AS hlc, d.diver_id AS diver '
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
    if (writerSchemas != null &&
        _writtenSinceLabelClear(row.read<String?>('hlc'), writerSchemas)) {
      continue;
    }
    final hit = scope.registries[row.read<String?>('diver')]?.match(
      serial: row.read<String?>('serial'),
      computer: row.read<String?>('computer'),
      slot: row.read<int?>('slot'),
    );
    if (hit == null) continue;
    final key = _key(hit.label);
    final name = _key(row.read<String>('name'));
    if (key.isEmpty || name != key || hit.keep.contains(name)) continue;
    await db.customUpdate(
      'UPDATE dive_tanks SET tank_name = NULL WHERE id = ?',
      variables: [Variable<String>(row.read<String>('id'))],
    );
    cleared++;
  }
  return cleared;
}

/// Whether a row stamped [hlc] was last written by a device that
/// [writerSchemas] says runs [transmitterLabelClearSchemaVersion] or later.
/// A row with no clock, or from a device not known, may be an older build's.
bool _writtenSinceLabelClear(String? hlc, Map<String, int> writerSchemas) {
  if (hlc == null || hlc.isEmpty) return false;
  final String deviceId;
  try {
    deviceId = Hlc.parse(hlc).nodeId;
  } on FormatException {
    return false;
  }
  final schema = writerSchemas[deviceId];
  return schema != null && schema >= transmitterLabelClearSchemaVersion;
}

/// The label an import's match would have filed on a cylinder, and the
/// names that match leaves the diver: a placed transmitter's cylinders'
/// labels (keyed as [_key]), which an import files since issue #5323.
typedef _Hit = ({String label, Set<String> keep});

/// One diver's registry entries, indexed as an import indexes them: the
/// configured fixed entries' labels, and the placed entries, by normalized
/// serial and by (dive computer, channel index).
class _Registry {
  final bySerial = <String, String>{};
  final byChannel = <(String, int), String>{};

  /// Transmitters placed on a configuration's cylinder, which an import
  /// looks up first.
  final placedSerials = <String, _Hit>{};
  final placedSlots = <(String, int), _Hit>{};

  /// The entry an import takes for a cylinder, as `TransmitterMatcher`
  /// resolves it: a placed transmitter first (by [serial], then by its
  /// [computer] and [slot]), then a fixed entry the same way. Null when
  /// none names the cylinder.
  _Hit? match({String? serial, String? computer, int? slot}) {
    final normalized = normalizeTransmitterSerial(serial);
    final key = computer != null && slot != null ? (computer, slot) : null;
    final placed =
        (normalized == null ? null : placedSerials[normalized]) ??
        (key == null ? null : placedSlots[key]);
    if (placed != null) return placed;
    final fixed =
        (normalized == null ? null : bySerial[normalized]) ??
        (key == null ? null : byChannel[key]);
    return fixed == null ? null : (label: fixed, keep: const <String>{});
  }
}

String _key(String text) => text.trim().toLowerCase();
