import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';

/// The O2 ranges the Refine sheet's gas chips saved until v429, and the
/// dive gas class each one now saves (issue #5510). Each range is the set of
/// `(op, value)` pairs on a cylinder's `o2` the chip wrote.
final _chipRanges = <(Set<(QueryOp, double)>, String)>[
  ({(QueryOp.gte, 20), (QueryOp.lte, 22)}, 'air'),
  ({(QueryOp.gte, 22)}, 'nitrox'),
  ({(QueryOp.lte, 21)}, 'trimix'),
];

/// The class a `tanks[...]` group names when its conditions are exactly one
/// old chip's range, or null.
String? _chipClass(ScopedNode node) {
  if (node.path.segments case ['tanks']) {
  } else {
    return null;
  }
  final inner = node.inner;
  final conditions = switch (inner) {
    AndNode(:final children) => children,
    ConditionNode() => [inner],
    _ => const <QueryNode>[],
  };
  final pairs = <(QueryOp, double)>{};
  for (final c in conditions) {
    if (c is! ConditionNode) return null;
    if (c.path.segments case ['o2']) {
    } else {
      return null;
    }
    final value = c.value;
    if (value is! NumberValue) return null;
    pairs.add((c.op, value.value));
  }
  if (pairs.length != conditions.length) return null;
  for (final (range, gas) in _chipRanges) {
    if (range.length == pairs.length && range.containsAll(pairs)) return gas;
  }
  return null;
}

/// [node] with every group the old gas chips saved (`tanks[o2 >= 22]` and
/// the Air and Trimix ranges) replaced by the dive gas class it stood for
/// (`gas = nitrox`), wherever it sits in the tree. Returns [node] itself
/// when nothing matched. A hand-typed group of the same shape is stored the
/// same way and is rewritten too, as Eric chose (issue #5510).
QueryNode rewriteLegacyGasChipRanges(QueryNode node) {
  switch (node) {
    case ScopedNode():
      final gas = _chipClass(node);
      if (gas != null) {
        return ConditionNode(
          FieldPath(const ['gas']),
          QueryOp.eq,
          EnumValue(gas),
        );
      }
      return node;
    case AndNode(:final children):
      final next = children.map(rewriteLegacyGasChipRanges).toList();
      return _same(next, children) ? node : AndNode(next);
    case OrNode(:final children):
      final next = children.map(rewriteLegacyGasChipRanges).toList();
      return _same(next, children) ? node : OrNode(next);
    case NotNode(:final child):
      final next = rewriteLegacyGasChipRanges(child);
      return identical(next, child) ? node : NotNode(next);
    case ConditionNode() || TextNode():
      return node;
  }
}

bool _same(List<QueryNode> a, List<QueryNode> b) {
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

/// A saved query's stored JSON with [rewriteLegacyGasChipRanges] applied.
/// Returns [value] itself when it is not a String of query JSON this build
/// reads, or when nothing in it changed.
Object? rewriteLegacyGasChipQueryJson(Object? value) {
  if (value is! String) return value;
  final QueryNode node;
  try {
    final decoded = jsonDecode(value);
    if (decoded is! Map) return value;
    node = queryNodeFromJson(decoded.cast<String, Object?>());
  } on Object {
    return value;
  }
  final rewritten = rewriteLegacyGasChipRanges(node);
  if (identical(rewritten, node)) return value;
  return jsonEncode(queryNodeToJson(rewritten));
}

/// Rewrites every dive search the old gas chips made (v429, issue #5510)
/// and returns how many it rewrote.
///
/// Each rewrite is an edit the next sync publishes: `updated_at` moves to
/// [nowMs] (now by default) and `hlc` is cleared, so `backfillMissingHlc`
/// stamps it and a peer takes it by its clock. Nothing rewrites a row as it
/// arrives or as a revert puts it back, because a search saved after v429
/// may hold the same shape on purpose (`tanks[o2 <= 21]`, typed or from
/// Explore's O2 range); every device then reads that one the same way. The
/// chips lived on the dive filter only, so only `dives` searches are read.
Future<int> repairLegacyGasChipSavedQueries(
  DatabaseConnectionUser db, {
  int? nowMs,
}) async {
  final rows = await db
      .customSelect(
        "SELECT id, query_json FROM saved_queries WHERE subject = 'dives' "
        "AND query_json LIKE '%\"tanks\"%' AND query_json LIKE '%\"o2\"%'",
      )
      .get();
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  var rewritten = 0;
  for (final row in rows) {
    final json = row.read<String>('query_json');
    final next = rewriteLegacyGasChipQueryJson(json);
    if (identical(next, json)) continue;
    await db.customUpdate(
      'UPDATE saved_queries SET query_json = ?, updated_at = ?, hlc = NULL '
      'WHERE id = ?',
      variables: [
        Variable<String>(next! as String),
        Variable<int>(now),
        Variable<String>(row.read<String>('id')),
      ],
    );
    rewritten++;
  }
  return rewritten;
}
