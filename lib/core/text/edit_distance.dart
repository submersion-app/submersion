import 'dart:math';
import 'dart:typed_data';

/// The three rows of the distance table a comparison can reach, reused from
/// one comparison to the next over a list. [width] is the length of the
/// longest second text, plus one.
class EditDistanceRows {
  EditDistanceRows(int width)
    : twoBack = Int32List(width),
      oneBack = Int32List(width),
      current = Int32List(width);

  final Int32List twoBack;
  final Int32List oneBack;
  final Int32List current;
}

/// Optimal string alignment distance: insert, delete, substitute, and the
/// transposition of two adjacent characters each cost one. Only a result
/// within [limit] is exact: past it, this stops as soon as it can tell.
int editDistanceWithin(
  int limit,
  String a,
  String b, [
  EditDistanceRows? rows,
]) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  final table = rows ?? EditDistanceRows(b.length + 1);
  var twoBack = table.twoBack;
  var oneBack = table.oneBack;
  var current = table.current;
  for (var j = 0; j <= b.length; j++) {
    oneBack[j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    final unitA = a.codeUnitAt(i - 1);
    current[0] = i;
    var currentMin = i;
    for (var j = 1; j <= b.length; j++) {
      final unitB = b.codeUnitAt(j - 1);
      var cell = min(
        min(oneBack[j] + 1, current[j - 1] + 1),
        oneBack[j - 1] + (unitA == unitB ? 0 : 1),
      );
      if (i > 1 &&
          j > 1 &&
          unitA == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == unitB) {
        cell = min(cell, twoBack[j - 2] + 1);
      }
      current[j] = cell;
      if (cell < currentMin) currentMin = cell;
    }
    // A row's minimum rises by at most one, so the row before this one is at
    // the limit or past it too, and a transposition from there costs one more:
    // no later row can come back within the limit.
    if (currentMin > limit) return limit + 1;
    final spare = twoBack;
    twoBack = oneBack;
    oneBack = current;
    current = spare;
  }
  return oneBack[b.length];
}
