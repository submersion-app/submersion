import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_merge_builder.dart';

Dive _dive(String id, int hour, {double? cost, String? currency}) => Dive(
  id: id,
  diverId: 'diver1',
  dateTime: DateTime.utc(2026, 7, 1, hour),
  entryTime: DateTime.utc(2026, 7, 1, hour),
  runtime: const Duration(minutes: 30),
  cost: cost,
  costCurrency: currency,
);

void main() {
  const builder = DiveMergeBuilder();

  // A dive's own cost (issue #5286): the amount and its currency are one
  // value, so a merge never pairs one dive's amount with another's currency.
  test('the cost and its currency come from the same dive', () {
    final merged = builder.build([
      _dive('a', 9, cost: 40),
      _dive('b', 10, cost: 1200, currency: 'THB'),
    ]).mergedDive;
    expect(merged.cost, 40);
    expect(merged.costCurrency, isNull);
  });

  test('a currency without an amount is not carried onto another cost', () {
    final merged = builder.build([
      _dive('a', 9, currency: 'USD'),
      _dive('b', 10, cost: 45, currency: 'EUR'),
    ]).mergedDive;
    expect(merged.cost, 45);
    expect(merged.costCurrency, 'EUR');
  });

  test('no dive with a cost leaves the merged dive without one', () {
    final merged = builder.build([
      _dive('a', 9, currency: 'USD'),
      _dive('b', 10),
    ]).mergedDive;
    expect(merged.cost, isNull);
    expect(merged.costCurrency, 'USD');
  });
}
