import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/time_slider.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  // The slider hands back its steps as fractions of its range, a hair below
  // the whole minute for some of them.
  testWidgets('every minute of the slider can be set', (tester) async {
    await tester.pumpWidget(
      testApp(overrides: await getBaseOverrides(), child: const TimeSlider()),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimeSlider)),
    );
    final min = container.read(calcMinTimeProvider);
    final steps = 120 - min;
    for (var step = 0; step <= steps; step++) {
      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(step / steps * (slider.max - slider.min) + slider.min);
      expect(container.read(calcTimeProvider), min + step);
    }
  });
}
