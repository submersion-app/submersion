import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/haptics/charge_haptics.dart';

import '../../support/haptics_recorder.dart';

void main() {
  Future<ChargeHaptics> charge(WidgetTester tester) async {
    late AppHaptics haptics;
    await tester.pumpWidget(
      withHaptics(
        Builder(
          builder: (context) {
            haptics = AppHaptics.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return ChargeHaptics(haptics, fillTime: const Duration(seconds: 1));
  }

  /// Feeds [charge] a frame every 10 ms of a one-second fill, from [from] to
  /// [to] progress.
  void sweep(ChargeHaptics charge, {double from = 0, double to = 1}) {
    for (var ms = (from * 1000).round(); ms <= (to * 1000).round(); ms += 10) {
      charge.update(ms / 1000);
    }
  }

  group('ChargeHaptics', () {
    testWidgets('a full charge ramps up and ends with one detent', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await charge(tester);

      sweep(haptics);
      await tester.pump();

      final selections = recorded.where((h) => h == Haptic.selection).length;
      final pulses = recorded.where((h) => h == Haptic.light).length;
      // 0-30 %: every 120 ms from 0, so 0, 120 and 240 ms.
      expect(selections, 3);
      // 30-60 % every 80 ms, 60-100 % every 50 ms.
      expect(pulses, greaterThanOrEqualTo(10));
      expect(recorded.last, Haptic.vibrate);
      expect(recorded.where((h) => h == Haptic.vibrate), hasLength(1));
    });

    testWidgets('the pulse gets denser as it charges', (tester) async {
      final recorded = recordHaptics();
      final haptics = await charge(tester);

      sweep(haptics, to: 0.6);
      await tester.pump();
      final middle = recorded.where((h) => h == Haptic.light).length;
      recorded.clear();
      sweep(haptics, from: 0.61, to: 0.99);
      await tester.pump();
      final end = recorded.where((h) => h == Haptic.light).length;

      // 30 % of the fill each, but 80 ms against 50 ms apart.
      expect(end, greaterThan(middle));
    });

    testWidgets('frames past full give no second detent', (tester) async {
      final recorded = recordHaptics();
      final haptics = await charge(tester);

      haptics.update(1);
      haptics.update(1);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });

    testWidgets('a reset starts the ramp over', (tester) async {
      final recorded = recordHaptics();
      final haptics = await charge(tester);

      haptics.update(1);
      haptics.reset();
      haptics.update(0);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.selection]);
    });

    testWidgets('running back gives no feedback', (tester) async {
      final recorded = recordHaptics();
      final haptics = await charge(tester);

      haptics.update(0.5);
      recorded.clear();
      haptics.update(0.4);
      haptics.update(0.2);
      await tester.pump();

      expect(recorded, isEmpty);
    });
  });
}
