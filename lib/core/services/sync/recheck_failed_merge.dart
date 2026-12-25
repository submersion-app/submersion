import 'package:submersion/core/services/sync/removed_cylinders_merge.dart';

/// Whether [entityType] carries `recheckFailedAt`, which
/// [withLatestRecheckFailure] joins.
bool hasRecheckFailure(String entityType) =>
    entityType == 'preDiveSessionItems';

/// [row] with the later of its and [other]'s `recheckFailedAt` (issue #6075).
/// "Found not done" is history that no write ever clears, so an answer given
/// on either device stands whichever copy of the checklist step wins the row.
/// Returns [row] itself when nothing changes, and for every other entity.
Map<String, dynamic> withLatestRecheckFailure(
  String entityType,
  Map<String, dynamic> row,
  Map<String, dynamic>? other,
) {
  if (other == null || !hasRecheckFailure(entityType)) return row;
  const key = 'recheckFailedAt';
  final mine = row[key] as int?;
  final theirs = other[key] as int?;
  if (theirs == null || (mine != null && mine >= theirs)) return row;
  return {...row, key: theirs};
}

/// [row], the copy that won, joined with the columns of [other] that only
/// ever grow: a dive's removed cylinders and a checklist step's last "found
/// not done". Returns [row] itself when nothing changes.
Map<String, dynamic> withGrowOnlyColumns(
  String entityType,
  Map<String, dynamic> row,
  Map<String, dynamic>? other,
) => withLatestRecheckFailure(
  entityType,
  withRemovedCylindersUnion(entityType, row, other),
  other,
);
