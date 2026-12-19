import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';

void main() {
  test('diver detection is off by default (issue #5887)', () {
    expect(diverDetectionEnabled, isFalse);
  });

  test('a test may turn it on and put it back', () {
    diverDetectionEnabled = true;
    addTearDown(resetDiverDetectionEnabled);

    expect(diverDetectionEnabled, isTrue);
    resetDiverDetectionEnabled();
    expect(diverDetectionEnabled, isFalse);
  });
}
