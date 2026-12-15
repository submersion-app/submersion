import 'package:submersion/core/database/database.dart';

/// Which stored tank row takes each parsed tank index of a computer's
/// reading, for a re-parse or a replace-source re-import of that computer.
///
/// A row's source index wins (a reassignment, issue #1314), so a diver who
/// reordered the cylinders or moved a series to another row keeps that.
/// Rows from before v200 carry no source index and fall back to their
/// order. The source-index match takes only rows of [computerId]; the
/// fallback also takes rows attributed to no computer (legacy and manual
/// rows), never another computer's row on a multi-source dive. A row marked
/// kNoSourceTankIndex takes nothing. Each row takes at most one index,
/// claimed in [parsedIndices] order.
///
/// An index missing from the result has no stored row.
Map<int, DiveTank> matchStoredTanks(
  List<DiveTank> stored,
  Iterable<int> parsedIndices, {
  required String? computerId,
}) {
  final matched = <int, DiveTank>{};
  final claimed = <String>{};

  DiveTank? rowFor(int index) {
    for (final t in stored) {
      if (claimed.contains(t.id)) continue;
      if (t.computerId != computerId) continue;
      if (t.sourceTankIndex == index) return t;
    }
    for (final t in stored) {
      if (claimed.contains(t.id)) continue;
      if (t.computerId != null && t.computerId != computerId) continue;
      if (t.sourceTankIndex == null && t.tankOrder == index) return t;
    }
    return null;
  }

  for (final index in parsedIndices) {
    final row = rowFor(index);
    if (row == null) continue;
    claimed.add(row.id);
    matched[index] = row;
  }
  return matched;
}

/// Whether [row], a cylinder with no computer and no source index, is one
/// the diver added in the editor rather than a legacy row of [computerId]'s
/// download, so a re-parse or Replace Source never pairs it by order alone.
///
/// [sourceAccounted] settles it: a download since #5520 accounts for its
/// dive, and a re-parse accounts for one only once every row it matched has
/// gained a source index. Otherwise a row of [computerId] with a source
/// index (downloaded since v200) shows the download indexed what it wrote,
/// but only for a row listed after it: an older Replace Source appended an
/// indexed cylinder after a legacy row it paired by order without indexing,
/// and that legacy row sits before it, while a cylinder the diver adds is
/// listed after the computer's.
bool isDiverAddedTank(
  DiveTank row,
  List<DiveTank> stored, {
  required String? computerId,
  required bool sourceAccounted,
}) {
  if (row.computerId != null || row.sourceTankIndex != null) return false;
  if (sourceAccounted) return true;
  return computerId != null &&
      stored.any(
        (r) =>
            r.computerId == computerId &&
            r.sourceTankIndex != null &&
            r.tankOrder < row.tankOrder,
      );
}
