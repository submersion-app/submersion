import 'package:drift/drift.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/connections/data/connections_edge_sql.dart';
import 'package:submersion/features/connections/data/connections_node_sql.dart';
import 'package:submersion/features/connections/data/connections_scope_sql.dart';
import 'package:submersion/features/connections/domain/entities/connection_edge.dart';
import 'package:submersion/features/connections/domain/entities/connection_kind.dart';
import 'package:submersion/features/connections/domain/entities/connection_node.dart';
import 'package:submersion/features/connections/domain/entities/node_ref.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';

/// The focus of an around view has no row in its label table.
class FocusNotFoundException implements Exception {
  const FocusNotFoundException(this.ref);
  final NodeRef ref;
  @override
  String toString() => 'FocusNotFoundException($ref)';
}

/// Row-level reads shared by the map and around loaders. Every query comes
/// from the scoped builders, so this file writes no SQL over `dives`.
class ConnectionsReader {
  const ConnectionsReader(this._db);

  final DatabaseConnectionUser _db;

  Future<List<ConnectionEdge>> edges(
    ConnectionKind kindA,
    ConnectionKind kindB, {
    required String? diverId,
    required DiveFilterState filter,
    Iterable<String>? restrictA,
    Iterable<String>? restrictB,
    Iterable<String>? excludeB,
    int minShared = 1,
  }) async {
    final q = buildEdgeSql(
      kindA: kindA,
      kindB: kindB,
      diverId: diverId,
      filter: filter,
      restrictA: restrictA,
      restrictB: restrictB,
      excludeB: excludeB,
      minShared: minShared,
    );
    return _edgeRows(kindA, kindB, q);
  }

  /// [edges] between entities of [kind] that are all in [ids], for a pair
  /// that may be dense (see buildSameKindEdgeSql).
  Future<List<ConnectionEdge>> edgesAmong(
    ConnectionKind kind,
    Iterable<String> ids, {
    required String? diverId,
    required DiveFilterState filter,
    int minShared = 1,
  }) async {
    if (ids.length < 2) return const [];
    final q = buildSameKindEdgeSql(
      kind: kind,
      ids: ids,
      diverId: diverId,
      filter: filter,
      minShared: minShared,
    );
    return _edgeRows(kind, kind, q);
  }

  /// [edges] between the entities of [kindA] and [kindB] in [kept], taking
  /// [edgesAmong] for a pair of one kind.
  Future<List<ConnectionEdge>> edgesWithin(
    ConnectionKind kindA,
    ConnectionKind kindB,
    Map<ConnectionKind, Set<String>> kept, {
    required String? diverId,
    required DiveFilterState filter,
    int minShared = 1,
  }) => kindA == kindB
      ? edgesAmong(
          kindA,
          kept[kindA]!,
          diverId: diverId,
          filter: filter,
          minShared: minShared,
        )
      : edges(
          kindA,
          kindB,
          diverId: diverId,
          filter: filter,
          restrictA: kept[kindA],
          restrictB: kept[kindB],
          minShared: minShared,
        );

  Future<List<ConnectionEdge>> _edgeRows(
    ConnectionKind kindA,
    ConnectionKind kindB,
    ({String sql, List<Object?> params}) q,
  ) async {
    final rows = await _db
        .customSelect(q.sql, variables: q.params.map(Variable.new).toList())
        .get();
    return [
      for (final r in rows)
        ConnectionEdge(
          source: NodeRef(kindA, r.read<String>('source')),
          target: NodeRef(kindB, r.read<String>('target')),
          weight: r.read<int>('weight'),
          firstDiveAt: wallClockUtcFromMillis(r.read<int>('first_ms')),
          lastDiveAt: wallClockUtcFromMillis(r.read<int>('last_ms')),
        ),
    ];
  }

  Future<List<ConnectionNode>> nodes(
    ConnectionKind kind, {
    required String? diverId,
    required DiveFilterState filter,
    Iterable<String>? onlyIds,
    String? labelLike,
    int? limit,
    bool byRank = false,
    ConnectionKind? sharedWith,
    NeighboursOf? neighboursOf,
  }) async {
    final q = buildNodeSql(
      kind: kind,
      diverId: diverId,
      filter: filter,
      onlyIds: onlyIds,
      labelLike: labelLike,
      limit: limit,
      byRank: byRank,
      sharedWith: sharedWith,
      neighboursOf: neighboursOf,
    );
    final rows = await _db
        .customSelect(q.sql, variables: q.params.map(Variable.new).toList())
        .get();
    final nodes = [
      for (final r in rows)
        ConnectionNode(
          ref: NodeRef(kind, r.read<String>('id')),
          label: _label(kind, r),
          diveCount: r.read<int>('dive_count'),
          firstDiveAt: wallClockUtcFromMillis(r.read<int>('first_ms')),
          subtitle: _subtitle(kind, r),
          photo: kind == ConnectionKind.buddy
              ? r.readNullable<Uint8List>('photo')
              : null,
        ),
    ];
    if (kind != ConnectionKind.buddy || nodes.isEmpty) return nodes;
    final roles = await _unanimousRoles(
      diverId,
      filter,
      nodes.map((n) => n.ref.id),
    );
    return [
      for (final n in nodes)
        roles.containsKey(n.ref.id)
            ? n.copyWith(subtitle: RoleSubtitle(roles[n.ref.id]!))
            : n,
    ];
  }

  /// How many entities of [kind] have a dive in scope, limited to
  /// [neighboursOf] when given.
  Future<int> nodeCount(
    ConnectionKind kind, {
    required String? diverId,
    required DiveFilterState filter,
    ConnectionKind? sharedWith,
    NeighboursOf? neighboursOf,
  }) async {
    final q = buildNodeCountSql(
      kind: kind,
      diverId: diverId,
      filter: filter,
      sharedWith: sharedWith,
      neighboursOf: neighboursOf,
    );
    final row = await _db
        .customSelect(q.sql, variables: q.params.map(Variable.new).toList())
        .getSingle();
    return row.read<int>('n');
  }

  /// The focus when it has no dive in scope: label only, zero dives.
  ///
  /// Reads only what [diverId] can see (their own entities, ownerless ones,
  /// gear shared with them, and the species catalogue), so a link to another
  /// profile's entity is not found rather than labelled. With no active
  /// diver everything is visible, as before profiles existed.
  Future<ConnectionNode> labelOnly(
    NodeRef ref, {
    required String? diverId,
  }) async {
    final t = kindTable(ref.kind);
    final visible = _visibleTo(ref.kind, t.table, diverId);
    final rows = await _db
        .customSelect(
          'SELECT ${t.labelColumn} AS label'
          '${ref.kind == ConnectionKind.buddy ? ', name_suffix' : ''} '
          'FROM ${t.table} '
          'WHERE id = ?${visible.sql}',
          variables: [Variable(ref.id), ...visible.params.map(Variable.new)],
        )
        .get();
    if (rows.isEmpty) throw FocusNotFoundException(ref);
    return ConnectionNode(
      ref: ref,
      label: _label(ref.kind, rows.single),
      diveCount: 0,
    );
  }

  /// The `AND ...` clause limiting [table] to what [diverId] can see.
  static ({String sql, List<Object?> params}) _visibleTo(
    ConnectionKind kind,
    String table,
    String? diverId,
  ) {
    if (diverId == null || kind == ConnectionKind.species) {
      return (sql: '', params: const []);
    }
    if (kind == ConnectionKind.equipment) {
      return (
        sql:
            ' AND (diver_id IS NULL OR diver_id = ? OR EXISTS ('
            'SELECT 1 FROM equipment_shares s '
            'WHERE s.equipment_id = $table.id AND s.diver_id = ?))',
        params: [diverId, diverId],
      );
    }
    return (sql: ' AND (diver_id IS NULL OR diver_id = ?)', params: [diverId]);
  }

  Future<Map<String, String>> _unanimousRoles(
    String? diverId,
    DiveFilterState filter,
    Iterable<String> buddyIds,
  ) async {
    final q = buildBuddyRoleSql(
      diverId: diverId,
      filter: filter,
      buddyIds: buddyIds,
    );
    final links = await _db
        .customSelect(q.sql, variables: q.params.map(Variable.new).toList())
        .get();
    if (links.isEmpty) return const {};
    final diveIds = {for (final r in links) r.read<String>('dive_id')}.toList();
    final junction = <(String, String), List<String>>{};
    const chunk = 900;
    for (var i = 0; i < diveIds.length; i += chunk) {
      final ids = diveIds.sublist(i, (i + chunk).clamp(0, diveIds.length));
      final rows = await _db
          .customSelect(
            'SELECT dive_id, buddy_id, role_id FROM dive_buddy_roles '
            'WHERE dive_id IN (${placeholders(ids.length)})',
            variables: ids.map(Variable.new).toList(),
          )
          .get();
      for (final row in rows) {
        junction
            .putIfAbsent((
              row.read<String>('dive_id'),
              row.read<String>('buddy_id'),
            ), () => [])
            .add(row.read<String>('role_id'));
      }
    }
    // Each buddy's roles on each of their dives (#1221); a role held on all
    // of them, and the only such role, becomes the subtitle.
    final setsByBuddy = <String, List<Set<String>>>{};
    for (final r in links) {
      final buddyId = r.read<String>('id');
      final diveId = r.read<String>('dive_id');
      setsByBuddy
          .putIfAbsent(buddyId, () => [])
          .add(
            DiveRoleSet.resolveBuddy(
              scalar: r.read<String>('role'),
              junction: junction[(diveId, buddyId)] ?? const [],
            ).toSet(),
          );
    }
    return {
      for (final entry in setsByBuddy.entries)
        if (entry.value.reduce((a, b) => a.intersection(b)) case final common
            when common.length == 1)
          entry.key: common.single,
    };
  }
}

/// A node's label: a buddy's name with its suffix (issue #5795), any other
/// entity's label as stored.
String _label(ConnectionKind kind, QueryRow r) {
  final label = r.read<String>('label');
  return kind == ConnectionKind.buddy
      ? buddyLabel(label, r.readNullable<String>('name_suffix'))
      : label;
}

NodeSubtitle? _subtitle(ConnectionKind kind, QueryRow r) {
  String? text(String column) {
    final v = r.readNullable<String>(column);
    return (v == null || v.trim().isEmpty) ? null : v.trim();
  }

  switch (kind) {
    case ConnectionKind.site:
      final parts = [text('region'), text('country')].nonNulls.toList();
      return parts.isEmpty ? null : TextSubtitle(parts.join(', '));
    case ConnectionKind.trip:
      // Trip dates are local instants, as the trip editor's date picker
      // saves them and TripRepository reads them back; a UTC decode put the
      // range a day early for divers east of UTC (issue #2808).
      // A trip not dated yet has no range to show (issue #5287).
      final start = r.readNullable<int>('start_date');
      final end = r.readNullable<int>('end_date');
      if (start == null || end == null) return null;
      return DateRangeSubtitle(
        DateTime.fromMillisecondsSinceEpoch(start),
        DateTime.fromMillisecondsSinceEpoch(end),
      );
    case ConnectionKind.diveCenter:
      final c = text('country');
      return c == null ? null : TextSubtitle(c);
    case ConnectionKind.equipment:
      final t = text('type');
      return t == null ? null : TextSubtitle(t);
    case ConnectionKind.species:
      final s = text('scientific_name');
      return s == null ? null : TextSubtitle(s);
    case ConnectionKind.diveComputer:
      final parts = [text('manufacturer'), text('model')].nonNulls.toList();
      return parts.isEmpty ? null : TextSubtitle(parts.join(' '));
    case ConnectionKind.buddy:
    case ConnectionKind.tag:
    case ConnectionKind.diveType:
    case ConnectionKind.course:
      return null;
  }
}
