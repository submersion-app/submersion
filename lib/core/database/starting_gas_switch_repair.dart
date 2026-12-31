import 'package:drift/drift.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/starting_gas_declaration.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// The schema whose rung removes the starting gas stored as a switch, and
/// from which no build stores one (issue #5582).
const startingSwitchRemovalSchemaVersion = 436;

/// Removes the switches that only declare the gas a dive starts on, and
/// returns how many it removed (issue #5582).
///
/// Until v436 a file import, and a resync from the file, stored the starting
/// gas as a switch at the first sample (a Subsurface `gaschange`, another
/// program's first-waypoint `<switchmix>`), so a single-gas dive showed a
/// switch marker at its start. Those rows are removed here where
/// [redundantStartingSwitchIds] finds them: every switch in the start
/// window names the cylinder the dive starts on without them, so nothing
/// the timeline, SAC or deco reads changes. A dive whose switches the diver
/// edited (`gas_switches_edited`) keeps them all.
///
/// Runs again after each inbound sync apply
/// (`SyncService._repairLegacyPeerRows`), since a peer still on an older
/// build goes on importing them. Every device removes the same rows, so no
/// tombstone is written and no sync stamp moves.
///
/// Raw SQL, as the other ladder helpers, so it keeps compiling against any
/// later shape of the generated classes. [diveIds] scopes it to those dives.
Future<int> removeRedundantStartingGasSwitches(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  final ids = await redundantStartingGasSwitchIds(db, diveIds: diveIds);
  final list = ids.toList();
  for (var i = 0; i < list.length; i += _idChunk) {
    final chunk = list.sublist(
      i,
      i + _idChunk < list.length ? i + _idChunk : list.length,
    );
    await db.customUpdate(
      'DELETE FROM gas_switches WHERE id IN (${_marks(chunk.length)})',
      variables: [for (final id in chunk) Variable<String>(id)],
    );
  }
  return list.length;
}

/// The ids [removeRedundantStartingGasSwitches] removes, on the dives of
/// [diveIds] (every dive when null) whose switches the diver has not
/// edited. Empty on a schema without the columns it reads.
Future<Set<String>> redundantStartingGasSwitchIds(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  if (!await _hasColumns(db)) return const {};
  // The dive's first sample, as the timeline reads it: its primary
  // series' start. 0 on a schema without series.
  final series = await tableColumnNames(db, 'dive_profile_series');
  final firstSample =
      series.containsAll(const {'dive_id', 'start_timestamp', 'is_primary'})
      ? '(SELECT MIN(p.start_timestamp) FROM dive_profile_series p '
            'WHERE p.dive_id = d.id AND p.is_primary = 1)'
      : 'NULL';
  final scope = diveIds?.toSet().toList();
  if (scope != null && scope.isEmpty) return const {};

  final candidates = <_Dive>[];
  Future<void> collect(List<String>? chunk) async {
    final rows = await db
        .customSelect(
          'SELECT d.id AS dive_id, d.dive_mode AS dive_mode, '
          '$firstSample AS first_sample '
          'FROM dives d WHERE COALESCE(d.gas_switches_edited, 0) = 0 '
          'AND EXISTS (SELECT 1 FROM gas_switches g WHERE g.dive_id = d.id)'
          '${chunk == null ? '' : ' AND d.id IN (${_marks(chunk.length)})'}',
          variables: [
            if (chunk != null)
              for (final id in chunk) Variable<String>(id),
          ],
        )
        .get();
    for (final row in rows) {
      final mode = row.read<String?>('dive_mode');
      candidates.add((
        id: row.read<String>('dive_id'),
        start: row.read<int?>('first_sample') ?? 0,
        onLoop: mode == 'ccr' || mode == 'scr',
      ));
    }
  }

  if (scope == null) {
    await collect(null);
  } else {
    for (var i = 0; i < scope.length; i += _idChunk) {
      await collect(
        scope.sublist(
          i,
          i + _idChunk < scope.length ? i + _idChunk : scope.length,
        ),
      );
    }
  }

  final redundant = <String>{};
  for (var i = 0; i < candidates.length; i += _idChunk) {
    final chunk = candidates.sublist(
      i,
      i + _idChunk < candidates.length ? i + _idChunk : candidates.length,
    );
    final byId = {for (final dive in chunk) dive.id: dive};
    final keys = [for (final dive in chunk) Variable<String>(dive.id)];
    // Only a dive with a switch in its start window can hold a declaration,
    // and nearly every dive with switches has one only later on.
    final switches = <String, List<GasSwitch>>{};
    final switchRows = await db
        .customSelect(
          'SELECT id, dive_id, tank_id, timestamp FROM gas_switches '
          'WHERE dive_id IN (${_marks(chunk.length)})',
          variables: keys,
        )
        .get();
    for (final row in switchRows) {
      final diveId = row.read<String>('dive_id');
      switches
          .putIfAbsent(diveId, () => [])
          .add(
            GasSwitch(
              id: row.read<String>('id'),
              diveId: diveId,
              timestamp: row.read<int>('timestamp'),
              tankId: row.read<String>('tank_id'),
              createdAt: _epoch,
            ),
          );
    }
    final opening = {
      for (final MapEntry(key: diveId, value: list) in switches.entries)
        if (list.any(
          (s) =>
              s.timestamp <= byId[diveId]!.start + startingSwitchGraceSeconds,
        ))
          diveId: list,
    };
    if (opening.isEmpty) continue;

    final tanks = <String, List<DiveTank>>{};
    final tankRows = await db
        .customSelect(
          'SELECT id, dive_id, tank_role, tank_order FROM dive_tanks '
          'WHERE dive_id IN (${_marks(opening.length)}) '
          'ORDER BY tank_order, rowid',
          variables: [for (final id in opening.keys) Variable<String>(id)],
        )
        .get();
    for (final row in tankRows) {
      tanks
          .putIfAbsent(row.read<String>('dive_id'), () => [])
          .add(
            DiveTank(
              id: row.read<String>('id'),
              role: TankRole.fromName(row.read<String>('tank_role')),
              order: row.read<int>('tank_order'),
            ),
          );
    }
    for (final MapEntry(key: diveId, value: list) in opening.entries) {
      final dive = byId[diveId]!;
      redundant.addAll(
        redundantStartingSwitchIds(
          tanks: tanks[diveId] ?? const [],
          switches: list,
          diveStart: dive.start,
          onLoop: dive.onLoop,
        ),
      );
    }
  }
  return redundant;
}

/// A dive with switches the diver has not edited: its first sample time
/// and whether it runs on the loop.
typedef _Dive = ({String id, int start, bool onLoop});

Future<bool> _hasColumns(DatabaseConnectionUser db) async =>
    (await tableColumnNames(
      db,
      'gas_switches',
    )).containsAll(const {'id', 'dive_id', 'tank_id', 'timestamp'}) &&
    (await tableColumnNames(
      db,
      'dives',
    )).containsAll(const {'id', 'gas_switches_edited', 'dive_mode'}) &&
    (await tableColumnNames(
      db,
      'dive_tanks',
    )).containsAll(const {'id', 'dive_id', 'tank_role', 'tank_order'});

String _marks(int count) => List.filled(count, '?').join(', ');

final _epoch = DateTime.utc(1970);

const _idChunk = 500;
