import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';

void main() {
  test('diver detection is on by default (issue #5887)', () {
    expect(diverDetectionEnabled, isTrue);
  });

  test('a test may turn it off and put it back', () {
    diverDetectionEnabled = false;
    addTearDown(resetDiverDetectionEnabled);

    expect(diverDetectionEnabled, isFalse);
    resetDiverDetectionEnabled();
    expect(diverDetectionEnabled, isTrue);
  });
}
