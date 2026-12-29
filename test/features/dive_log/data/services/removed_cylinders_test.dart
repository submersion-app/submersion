import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

void main() {
  const back = RemovedCylinder(
    tankOrder: 1,
    sourceTankIndex: 1,
    computerId: 'comp-1',
    transmitterSerial: '109623',
    startPressure: 200,
    o2Percent: 32,
    hePercent: 0,
  );

  test('a record survives encoding', () {
    final record = const RemovedCylinders(
      reconciled: {'src-1'},
    ).withRemoved([back]);

    final decoded = RemovedCylinders.decode(record.encode());

    expect(decoded.reconciled, {'src-1'});
    expect(decoded.removed.single.toJson(), back.toJson());
  });

  test('no value, or one this version cannot read, is an empty record', () {
    for (final json in [null, '', 'not json', '[1, 2]', '{"removed": 3}']) {
      final record = RemovedCylinders.decode(json);
      expect(record.reconciled, isEmpty, reason: json);
      expect(record.removed, isEmpty, reason: json);
    }
  });

  test('an entry without an order is skipped, the rest kept', () {
    final record = RemovedCylinders.decode(
      '{"reconciled": ["src-1", 7], "removed": [{"start": 200}, '
      '{"order": 0}]}',
    );

    expect(record.reconciled, {'src-1'});
    expect(record.removed.map((c) => c.tankOrder), [0]);
    expect(record.removed.single.o2Percent, 21.0);
  });

  test('the same cylinder removed again is recorded once', () {
    final record = const RemovedCylinders().withRemoved([back]).withRemoved([
      back,
      const RemovedCylinder(tankOrder: 2),
    ]);

    expect(record.removed.map((c) => c.tankOrder), [1, 2]);
  });

  test('a dive with no source row is recorded under the empty key', () {
    final record = const RemovedCylinders().reconciledFor(null);

    expect(record.isReconciled(null), isTrue);
    expect(record.isReconciled('src-1'), isFalse);
  });

  test('a re-parse reads a removed cylinder by its computer and index', () {
    expect(back.isParsedTank(computerId: 'comp-1', index: 1), isTrue);
    expect(back.isParsedTank(computerId: 'comp-1', index: 0), isFalse);
    expect(back.isParsedTank(computerId: 'comp-2', index: 1), isFalse);
    // A row with no source index is read by its order, as before v200.
    const legacy = RemovedCylinder(tankOrder: 3);
    expect(legacy.isParsedTank(computerId: 'comp-1', index: 3), isTrue);
  });
}
