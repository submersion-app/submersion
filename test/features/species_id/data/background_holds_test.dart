import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/services/background_holds.dart';

void main() {
  test('held only while a hold is open', () {
    final holds = BackgroundHolds();
    addTearDown(holds.dispose);
    expect(holds.held, isFalse);
    final release = holds.hold();
    expect(holds.held, isTrue);
    release();
    expect(holds.held, isFalse);
  });

  test('releasing a hold twice lets go of it once', () {
    final holds = BackgroundHolds();
    addTearDown(holds.dispose);
    final first = holds.hold();
    holds.hold();
    first();
    first();
    expect(holds.held, isTrue);
  });

  test('tells listeners only when held changes', () {
    final holds = BackgroundHolds();
    addTearDown(holds.dispose);
    var told = 0;
    holds.addListener(() => told++);
    final a = holds.hold();
    final b = holds.hold();
    expect(told, 1);
    a();
    expect(told, 1);
    b();
    expect(told, 2);
  });

  test('a release after dispose does nothing', () {
    final holds = BackgroundHolds();
    final release = holds.hold();
    holds.dispose();
    expect(release, returnsNormally);
  });
}
