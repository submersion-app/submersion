import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The fill card a tank was filled from (issue #6093).
void main() {
  const tank = DiveTank(id: 't', fillCardId: 'c1', fillCardFills: 2);

  test('an edit carries the card and its fills', () {
    final edited = tank.copyWith(startPressure: 210);
    expect(edited.fillCardId, 'c1');
    expect(edited.fillCardFills, 2);
  });

  test('clearing the card clears its fills with it', () {
    final cleared = tank.copyWith(clearFillCard: true);
    expect(cleared.fillCardId, isNull);
    expect(cleared.fillCardFills, isNull);
  });

  test('tanks that differ only in the fills are not equal', () {
    expect(tank.copyWith(fillCardFills: 1), isNot(tank));
    expect(tank.copyWith(fillCardFills: 2), tank);
  });
}
