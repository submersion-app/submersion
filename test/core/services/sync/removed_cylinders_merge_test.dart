import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/sync/removed_cylinders_merge.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// A removal recorded on one device survives a dive edit made on another
/// (issue #5520): sync merges the record by union whichever copy wins.
void main() {
  String record(List<int> orders, {Set<String> reconciled = const {}}) =>
      RemovedCylinders(reconciled: reconciled).withRemoved([
        for (final o in orders) RemovedCylinder(tankOrder: o),
      ]).encode();

  test('each device\'s removals and accounted sources are kept', () {
    final merged = RemovedCylinders.decode(
      RemovedCylinders.union(
        record([1], reconciled: {'src-a'}),
        record([1, 2], reconciled: {'src-b'}),
      ),
    );

    expect(merged.removed.map((c) => c.tankOrder), [1, 2]);
    expect(merged.reconciled, {'src-a', 'src-b'});
  });

  test('a side with no record takes the other\'s', () {
    expect(RemovedCylinders.union(null, record([1])), record([1]));
    expect(RemovedCylinders.union(record([1]), null), record([1]));
    expect(RemovedCylinders.union(null, null), isNull);
  });

  test('the winning dive row gains the losing copy\'s removals', () {
    final winner = {'id': 'd1', 'notes': 'new', 'removedCylinders': null};
    final loser = {
      'id': 'd1',
      'notes': 'old',
      'removedCylinders': record([1]),
    };

    final row = withRemovedCylindersUnion('dives', winner, loser);

    expect(row['notes'], 'new');
    expect(row['removedCylinders'], record([1]));
  });

  test('a row that already holds everything is returned as it is', () {
    final row = {
      'id': 'd1',
      'removedCylinders': record([1]),
    };

    expect(
      identical(withRemovedCylindersUnion('dives', row, row), row),
      isTrue,
    );
    expect(
      identical(withRemovedCylindersUnion('dives', row, {'id': 'd1'}), row),
      isTrue,
    );
  });

  test('other entities are left alone', () {
    final row = {'id': 't1', 'removedCylinders': null};
    final other = {
      'id': 't1',
      'removedCylinders': record([1]),
    };

    expect(
      identical(withRemovedCylindersUnion('trips', row, other), row),
      isTrue,
    );
  });
}
