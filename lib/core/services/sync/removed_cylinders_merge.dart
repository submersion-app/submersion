import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// [row] with its dive's `removedCylinders` merged by union with [other]'s
/// (issue #5520). The column only grows: a removal or an accounted-for
/// source recorded on either device stands, whichever copy of the dive wins
/// the row, or a later resync would add the removed cylinder back. Returns
/// [row] itself when nothing changes, and for every other entity.
Map<String, dynamic> withRemovedCylindersUnion(
  String entityType,
  Map<String, dynamic> row,
  Map<String, dynamic>? other,
) {
  const key = 'removedCylinders';
  if (entityType != 'dives' || other == null) return row;
  final mine = row[key] as String?;
  final merged = RemovedCylinders.union(mine, other[key] as String?);
  if (merged == mine) return row;
  return {...row, key: merged};
}
