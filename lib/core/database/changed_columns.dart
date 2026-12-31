import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

/// The columns, by SQL name, whose value [write] would change on [stored]: a
/// column [write] leaves absent, or one named in [ignore], never counts.
///
/// A writer that restamps a row's sync clock calls this first, so the stamp
/// follows a real change. Dives, data sources and cylinders resolve whole-row
/// by clock, so a fresh stamp on a row a write left as it was makes this
/// device's copy beat an edit another device made and has not synced yet
/// (issue #5529). [ignore] names the bookkeeping columns the write always
/// sets, such as `updated_at`.
Set<String> changedColumns<D>(
  Insertable<D> write,
  Insertable<D> stored, {
  Set<String> ignore = const {},
}) {
  final before = stored.toColumns(false);
  return {
    for (final MapEntry(:key, :value) in write.toColumns(false).entries)
      if (!ignore.contains(key) && !_sameValue(value, before[key])) key,
  };
}

/// Whether two column values hold the same thing. A value that is not a
/// plain variable (an SQL expression) is never known to be the same, so it
/// counts as a change.
bool _sameValue(Expression<Object> written, Expression<Object>? stored) {
  if (written is! Variable || stored is! Variable) return false;
  final a = written.value;
  final b = stored.value;
  // The same instant, whether one side was read back local and the other
  // built in UTC: DateTime's own == tells those apart. Drift stores a
  // DateTime as whole Unix seconds, so a written value with milliseconds
  // reads back without them; compared any finer, it would never match.
  if (a is DateTime && b is DateTime) {
    return a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;
  }
  // Blobs (raw dive data) are compared by content, not identity.
  if (a is List<int> && b is List<int>) {
    return const ListEquality<int>().equals(a, b);
  }
  return a == b;
}
