import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/text/edit_distance.dart';

/// The bounded edit distance the query suggester and the equipment
/// catalogue's typo rule share.
void main() {
  test('counts an added, dropped, changed or swapped letter as one edit', () {
    expect(editDistanceWithin(2, 'perdx', 'perdix'), 1);
    expect(editDistanceWithin(2, 'suuntoo', 'suunto'), 1);
    expect(editDistanceWithin(2, 'garmim', 'garmin'), 1);
    expect(editDistanceWithin(2, 'peridx', 'perdix'), 1);
  });

  test('is zero for the same text and the length against nothing', () {
    expect(editDistanceWithin(0, 'perdix', 'perdix'), 0);
    expect(editDistanceWithin(3, '', 'abc'), 3);
    expect(editDistanceWithin(3, 'abc', ''), 3);
  });

  test('gives more than the limit once past it', () {
    expect(editDistanceWithin(1, 'mares', 'bare'), greaterThan(1));
    expect(editDistanceWithin(1, 'ab', 'abcdef'), greaterThan(1));
  });

  test('rows shared by several calls do not change the answers', () {
    final rows = EditDistanceRows('shearwater'.length + 1);
    expect(editDistanceWithin(2, 'shearwatr', 'shearwater', rows), 1);
    expect(editDistanceWithin(2, 'perdx', 'perdix', rows), 1);
    expect(editDistanceWithin(2, 'shearwatr', 'shearwater', rows), 1);
  });
}
