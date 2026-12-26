import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';

import '../../../helpers/fill_cards.dart';

/// What is left on a fill card and what a fill of it costs (issue #6093).
void main() {
  test('fills left is the capacity less the dives and the other fills', () {
    final usage = FillCardUsage.of(
      fillCard(capacity: 8, other: 1, price: 75),
      usedOnDives: 2,
    );
    expect(usage.left, 5);
    expect(usage.used, 3);
    expect(usage.usedUp, isFalse);
    expect(usage.over, 0);
    expect(usage.pricePerFill, 9.375);
    expect(usage.currency, 'EUR');
  });

  test('the last fill uses the card up', () {
    final usage = FillCardUsage.of(fillCard(capacity: 3), usedOnDives: 3);
    expect(usage.left, 0);
    expect(usage.usedUp, isTrue);
    expect(usage.over, 0);
  });

  test('a card can go over', () {
    final usage = FillCardUsage.of(fillCard(capacity: 8), usedOnDives: 9);
    expect(usage.left, -1);
    expect(usage.usedUp, isTrue);
    expect(usage.over, 1);
  });

  test('a card with no usable capacity counts, and has no price per fill', () {
    for (final capacity in [null, 0]) {
      final usage = FillCardUsage.of(
        fillCard(capacity: capacity, other: 1, price: 75),
        usedOnDives: 2,
      );
      expect(usage.left, isNull);
      expect(usage.used, 3);
      expect(usage.usedUp, isFalse);
      expect(usage.over, 0);
      expect(usage.pricePerFill, isNull);
    }
  });

  test('a card with no price has no price per fill', () {
    expect(
      FillCardUsage.of(fillCard(capacity: 8), usedOnDives: 0).pricePerFill,
      isNull,
    );
  });

  group('daysUntil', () {
    test('counts calendar days across a clock change', () {
      // Europe moves its clocks on 28 March 2027, Sydney on 4 April 2027.
      expect(daysUntil(DateTime(2027, 3, 29), DateTime(2027, 3, 27)), 2);
      expect(daysUntil(DateTime(2027, 4, 5), DateTime(2027, 4, 3)), 2);
    });

    test('ignores the time of day', () {
      expect(daysUntil(DateTime(2027, 3, 12), DateTime(2027, 3, 11, 23)), 1);
      expect(daysUntil(DateTime(2027, 3, 12), DateTime(2027, 3, 12, 23)), 0);
    });

    test('is negative once the day has passed', () {
      expect(daysUntil(DateTime(2027, 3, 12), DateTime(2027, 3, 14)), -2);
    });
  });
}
