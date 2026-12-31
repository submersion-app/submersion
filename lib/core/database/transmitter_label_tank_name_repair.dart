import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/core/services/sync/hlc.dart';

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
/// files since issue #5323. Where no entry matches as an import matches,
/// an entry with no serial is matched as "Apply to dives" matched it
/// (`TransmitterRepository._tanksForEntry`): by the cylinder's computer or
/// its dive's, and its source index or else its order, never for a
/// cylinder a file import brought in.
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
/// dives' cylinders; [tankIds], when given, to those cylinders alone.
///
/// Who last wrote a cylinder decides whether its name may be cleared: a
/// build at or past [transmitterLabelClearSchemaVersion] files no label, so
/// a name it wrote is one the diver chose, even one equal to the label.
/// With [writerSchemas] (each device's schema, by id), a cylinder such a
/// build last wrote is kept. With [knownOlderWritersOnly] too, the name's
/// own history decides rather than the row's last writer, who may only have
/// changed a pressure: the newest change log entry that set it (the row's
/// insert, or a change of `tank_name`) must have come in by sync from a
/// device known to be older. A name set here, by a newer or unknown device,
/// or with no entry left in the log, is kept. [ownRowsOnly], for the upgrade, which knows no other
/// device's build, clears only what this device wrote itself or what
/// carries no clock, and of those only a name the change log shows set here
/// rather than by a sync, since this device may only have edited a pressure
/// on a name a newer peer chose (a name with no entry left is kept); the
/// rest waits for the first sync
/// (`SyncService._sweepPeerTankLabels`). A library that has never synced
/// holds no other device's rows, whatever its clocks say (a backup restored
/// onto a new install keeps the old install's id), so there it clears all.
Future<int> clearTransmitterLabelTankNames(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
  Iterable<String>? tankIds,
  Map<String, int>? writerSchemas,
  bool knownOlderWritersOnly = false,
  bool ownRowsOnly = false,
}) async {
  final tankColumns = await tableColumnNames(db, 'dive_tanks');
  if (!tankColumns.containsAll(const {
    'id',
    'dive_id',
    'tank_name',
    'transmitter_serial',
    'computer_id',
    'source_tank_index',
    'tank_order',
    'hlc',
  })) {
    return 0;
  }
  if (!(await tableColumnNames(db, 'dives')).contains('diver_id')) return 0;
  final registries = await _registries(db);
  if (registries.isEmpty) return 0;
  final own = ownRowsOnly ? await _ownWriter(db) : null;
  bool mayClear(String? hlc) {
    final node = _writerOf(hlc);
    if (own != null) {
      // Before any sync there is no other device's row to keep.
      return !own.synced || node == null || node == own.node;
    }
    // The name's history decides there instead ([_namedByOlderPeer]).
    if (writerSchemas == null || knownOlderWritersOnly) return true;
    final schema = node == null ? null : writerSchemas[node];
    return schema == null || schema < transmitterLabelClearSchemaVersion;
  }

  final hasLog = await _hasChangeLog(db);
  final scope = (
    registries: registries,
    mayClear: mayClear,
    nameCheck: own != null
        // A row this device last wrote may hold a name a sync brought in,
        // which only the sweep, knowing the sender's build, can judge. So
        // on a library that has synced, a name is cleared only when the log
        // shows it set here; one with no entry left is kept.
        ? (own.synced
              ? hasLog
                    ? (String tankId) async {
                        final setter = await _nameSetter(db, tankId);
                        return setter != null && setter.source != 'sync';
                      }
                    : (String _) async => false
              : null)
        : knownOlderWritersOnly && writerSchemas != null
        // With no change log, no name's history can be placed: all kept.
        ? hasLog
              ? (String tankId) => _namedByOlderPeer(db, tankId, writerSchemas)
              : (String _) async => false
        : null,
    legacy: await _legacySlotSql(db),
  );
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

/// A fingerprint of what the clear matches against: every column of the
/// transmitter registry it reads, and of the configuration cylinders that
/// place transmitters, with each configuration's diver. It changes with
/// any of them, so a caller that cleared against one can tell when to
/// clear again. The tables hold a diver's handful of transmitters and
/// cylinders, so their contents are the fingerprint itself.
Future<String> transmitterRegistryStamp(DatabaseConnectionUser db) async {
  final transmitters = await tableColumnNames(db, 'transmitters');
  final items = await tableColumnNames(db, 'cylinder_config_items');
  final configs = await tableColumnNames(db, 'cylinder_configs');
  String column(Set<String> columns, String alias, String name) =>
      columns.contains(name) ? '$alias.$name' : 'NULL';
  final parts = <String>[];
  if (transmitters.contains('id')) {
    final rows = await db
        .customSelect(
          'SELECT ${[
            for (final name in const ['id', 'diver_id', 'transmitter_serial', 'dive_computer_id', 'channel_index', 'label', 'is_configured', 'transmitter_equipment_id', 'updated_at']) column(transmitters, 't', name),
          ].join(', ')} FROM transmitters t ORDER BY t.id',
        )
        .get();
    parts.addAll(rows.map((r) => r.data.values.join('\u0001')));
  }
  parts.add('\u0002');
  if (items.containsAll(const {'id', 'config_id'}) && configs.contains('id')) {
    final rows = await db
        .customSelect(
          'SELECT i.id, ${column(items, 'i', 'transmitter_equipment_id')}, '
          '${column(items, 'i', 'label')}, '
          '${column(configs, 'c', 'diver_id')} '
          'FROM cylinder_config_items i '
          'JOIN cylinder_configs c ON c.id = i.config_id ORDER BY i.id',
        )
        .get();
    parts.addAll(rows.map((r) => r.data.values.join('\u0001')));
  }
  return parts.join('\n');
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

/// What [_clear] matches against, which writers it trusts, and the SQL that
/// reads a cylinder's dive computer and whether a file import brought it in
/// (`NULL` and `0` on a schema without them).
typedef _Scope = ({
  _Registries registries,
  bool Function(String? hlc) mayClear,
  Future<bool> Function(String tankId)? nameCheck,
  ({String diveComputer, String fileImport}) legacy,
});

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
  // as it did in the matcher that filed these names.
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
    final serial = _filedSerial(row.read<String?>('transmitter_serial'));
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
    // Apply to dives fills an entry with no serial by its channel alone.
    if (serial == null && slot != null) registry.applySlots[slot] = label;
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
    registry.applySlots.removeWhere(
      (key, _) => registry.placedSlots.containsKey(key),
    );
  }
  return byDiver;
}

/// The SQL for a cylinder's dive computer and whether a file import brought
/// it in: one with neither a source index nor a computer of its own, on a
/// dive whose primary source was a file (#4347). `NULL` and `0` where the
/// schema has no such columns.
Future<({String diveComputer, String fileImport})> _legacySlotSql(
  DatabaseConnectionUser db,
) async {
  final dives = await tableColumnNames(db, 'dives');
  final sources = await tableColumnNames(db, 'dive_data_sources');
  final diveComputer = dives.contains('computer_id') ? 'd.computer_id' : 'NULL';
  final fileImport =
      sources.containsAll(const {'dive_id', 'is_primary', 'source_file_format'})
      ? '(tk.source_tank_index IS NULL AND tk.computer_id IS NULL '
            'AND EXISTS (SELECT 1 FROM dive_data_sources s '
            'WHERE s.dive_id = d.id AND s.is_primary = 1 '
            'AND s.source_file_format IS NOT NULL))'
      : '0';
  return (diveComputer: diveComputer, fileImport: fileImport);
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
  final ids = filter?.ids;
  final scoped = filter == null
      ? ''
      : 'AND tk.${filter.column} IN '
            '(${List.filled(filter.ids.length, '?').join(', ')})';
  final rows = await db
      .customSelect(
        'SELECT tk.id AS id, tk.tank_name AS name, '
        'tk.transmitter_serial AS serial, tk.computer_id AS computer, '
        'tk.source_tank_index AS slot, tk.tank_order AS tank_order, '
        'tk.hlc AS hlc, d.diver_id AS diver, '
        '${scope.legacy.diveComputer} AS dive_computer, '
        '${scope.legacy.fileImport} AS file_import '
        'FROM dive_tanks tk JOIN dives d ON d.id = tk.dive_id '
        "WHERE tk.tank_name IS NOT NULL AND TRIM(tk.tank_name) != '' "
        'AND (tk.transmitter_serial IS NOT NULL OR tk.computer_id IS NOT NULL '
        '${scope.legacy.diveComputer == 'NULL' ? '' : 'OR d.computer_id IS NOT NULL'}) '
        '$scoped',
        variables: [
          if (ids != null)
            for (final id in ids) Variable<String>(id),
        ],
      )
      .get();

  var cleared = 0;
  for (final row in rows) {
    if (!scope.mayClear(row.read<String?>('hlc'))) continue;
    final hit = scope.registries[row.read<String?>('diver')]?.match(
      serial: row.read<String?>('serial'),
      computer: row.read<String?>('computer'),
      slot: row.read<int?>('slot'),
      diveComputer: row.read<String?>('dive_computer'),
      order: row.read<int?>('tank_order'),
      fileImport: row.read<int>('file_import') != 0,
    );
    if (hit == null) continue;
    final key = _key(hit.label);
    final name = _key(row.read<String>('name'));
    if (key.isEmpty || name != key || hit.keep.contains(name)) continue;
    final nameCheck = scope.nameCheck;
    if (nameCheck != null && !await nameCheck(row.read<String>('id'))) {
      continue;
    }
    await db.customUpdate(
      'UPDATE dive_tanks SET tank_name = NULL WHERE id = ?',
      variables: [Variable<String>(row.read<String>('id'))],
    );
    cleared++;
  }
  return cleared;
}

/// Whether the newest change log entry that set cylinder [tankId]'s name
/// (its insert, or a change of `tank_name`) came in by sync from a device
/// [writerSchemas] knows to run a build older than
/// [transmitterLabelClearSchemaVersion]. False with no such entry. Needs a
/// change log ([_hasChangeLog]).
Future<bool> _namedByOlderPeer(
  DatabaseConnectionUser db,
  String tankId,
  Map<String, int> writerSchemas,
) async {
  final setter = await _nameSetter(db, tankId);
  if (setter?.source != 'sync') return false;
  final device = setter?.device;
  final schema = device == null ? null : writerSchemas[device];
  return schema != null && schema < transmitterLabelClearSchemaVersion;
}

/// The source and device of the newest change log entry that set cylinder
/// [tankId]'s name (its insert, or a change of `tank_name`), or null when
/// the log holds none. Needs a change log ([_hasChangeLog]).
Future<({String? source, String? device})?> _nameSetter(
  DatabaseConnectionUser db,
  String tankId,
) async {
  final row = await db
      .customSelect(
        'SELECT o.source AS source, o.device_id AS device '
        'FROM change_log_events e '
        'LEFT JOIN change_log_operations o ON o.id = e.operation_id '
        "WHERE e.table_name = 'dive_tanks' AND e.record_id = ? "
        "AND (e.action = 'I' OR EXISTS (SELECT 1 FROM change_log_fields f "
        "WHERE f.event_id = e.id AND f.column_name = 'tank_name')) "
        'ORDER BY e.id DESC LIMIT 1',
        variables: [Variable<String>(tankId)],
      )
      .getSingleOrNull();
  if (row == null) return null;
  return (
    source: row.read<String?>('source'),
    device: row.read<String?>('device'),
  );
}

/// Whether the database keeps the change log [_namedByOlderPeer] reads.
Future<bool> _hasChangeLog(DatabaseConnectionUser db) async =>
    (await tableColumnNames(
      db,
      'change_log_operations',
    )).containsAll(const {'id', 'source', 'device_id'}) &&
    (await tableColumnNames(db, 'change_log_fields')).isNotEmpty &&
    (await tableColumnNames(db, 'change_log_events')).isNotEmpty;

/// The device that last wrote a row stamped [hlc], or null for a row with
/// no readable clock.
String? _writerOf(String? hlc) {
  if (hlc == null || hlc.isEmpty) return null;
  try {
    return Hlc.parse(hlc).nodeId;
  } on FormatException {
    return null;
  }
}

/// This device's id, the node its clock stamps rows with, and whether the
/// library has ever synced: a baseline, an accepted library epoch, a remote
/// file or a peer cursor, the marks only a sync leaves. Local writes queue
/// sync records with no sync at all, so those do not count.
Future<({String? node, bool synced})> _ownWriter(
  DatabaseConnectionUser db,
) async {
  final columns = await tableColumnNames(db, 'sync_metadata');
  if (!columns.contains('device_id')) return (node: null, synced: false);
  final marks = [
    for (final column in const [
      'last_sync_timestamp',
      'last_accepted_epoch_id',
      'remote_file_id',
    ])
      if (columns.contains(column)) '$column IS NOT NULL',
  ];
  final row = await db
      .customSelect(
        'SELECT device_id, '
        '${marks.isEmpty ? '0' : '(${marks.join(' OR ')})'} AS synced '
        'FROM sync_metadata LIMIT 1',
      )
      .getSingleOrNull();
  final cursors = await tableColumnNames(db, 'sync_peer_cursors');
  final peers =
      cursors.isNotEmpty &&
      await db
              .customSelect('SELECT 1 FROM sync_peer_cursors LIMIT 1')
              .getSingleOrNull() !=
          null;
  return (
    node: row?.read<String?>('device_id'),
    synced: (row != null && row.read<int>('synced') != 0) || peers,
  );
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

  /// Configured fixed entries with no serial, by (dive computer, channel
  /// index): what "Apply to dives" matched by channel alone.
  final applySlots = <(String, int), String>{};

  /// The entry an import takes for a cylinder, as `TransmitterMatcher`
  /// resolves it: a placed transmitter first (by [serial], then by its
  /// [computer] and [slot]), then a fixed entry the same way. Failing those,
  /// an entry with no serial as "Apply to dives" matched it: by [computer]
  /// or [diveComputer] and [slot] or else [order], unless a file import
  /// brought the cylinder in ([fileImport]). Null when none names it.
  _Hit? match({
    String? serial,
    String? computer,
    int? slot,
    String? diveComputer,
    int? order,
    bool fileImport = false,
  }) {
    final normalized = _filedSerial(serial);
    final key = computer != null && slot != null ? (computer, slot) : null;
    final placed =
        (normalized == null ? null : placedSerials[normalized]) ??
        (key == null ? null : placedSlots[key]);
    if (placed != null) return placed;
    final fixed =
        (normalized == null ? null : bySerial[normalized]) ??
        (key == null ? null : byChannel[key]);
    if (fixed != null) return (label: fixed, keep: const <String>{});
    final channel = slot ?? order;
    if (fileImport || channel == null) return null;
    for (final c in {?computer, ?diveComputer}) {
      final applied = applySlots[(c, channel)];
      if (applied != null) return (label: applied, keep: const <String>{});
    }
    return null;
  }
}

String _key(String text) => text.trim().toLowerCase();

/// [serial] as the builds that filed these names compared it: trimmed, its
/// leading zeros kept, and none when blank or all zeros. Not
/// `normalizeTransmitterSerial`, which since issue #3367 reads 076287 as
/// 76287 and would match a label no build filed.
String? _filedSerial(String? serial) {
  final trimmed = serial?.trim() ?? '';
  return trimmed.replaceAll('0', '').isEmpty ? null : trimmed;
}
