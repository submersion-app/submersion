import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/haptics/scrubber_haptics.dart';

import '../../support/haptics_recorder.dart';

void main() {
  Future<AppHaptics> enabledHaptics(WidgetTester tester) async {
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
    return haptics;
  }

  group('ScrubberHaptics', () {
    late Duration now;
    setUp(() => now = Duration.zero);

    Future<ScrubberHaptics> scrubber(
      WidgetTester tester, {
      List<int> boundaries = const [0, 10, 20, 30],
      int lastSlot = 99,
    }) async => ScrubberHaptics(
      await enabledHaptics(tester),
      boundaries: boundaries,
      lastSlot: lastSlot,
      elapsed: () => now,
    );

    testWidgets('grabbing the thumb confirms', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.grab();
      await tester.pump();

      expect(recorded, [Haptic.medium]);
    });

    testWidgets('each entry within a bucket ticks finely', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(11, 12);
      now += ScrubberHaptics.entryGap;
      haptics.moved(12, 13);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection]);
    });

    testWidgets('a fast drag pulses instead of buzzing', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      // Ten entries in 100 ms: a tick at 0 and at 70 ms, the rest dropped.
      for (var slot = 11; slot < 20; slot++) {
        haptics.moved(slot, slot + 1);
        now += const Duration(milliseconds: 10);
      }
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection]);
    });

    testWidgets('crossing a boundary gives a firmer detent, either way', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += ScrubberHaptics.boundaryGap;
      haptics.moved(10, 9);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.light]);
    });

    testWidgets('a boundary right after an entry tick waits for its gap', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(8, 9);
      now += const Duration(milliseconds: 20);
      haptics.moved(9, 10);
      now += ScrubberHaptics.boundaryGap;
      haptics.moved(19, 20);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.light]);
    });

    testWidgets('a jump over several boundaries gives one detent', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(5, 35);
      await tester.pump();

      expect(recorded, [Haptic.light]);
    });

    testWidgets('reaching either end gives a detent, even inside the gap', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      haptics.moved(50, 99);
      haptics.moved(99, 99);
      haptics.moved(3, 0);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.light, Haptic.light]);
    });

    testWidgets('unsorted boundaries work too', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const [30, 10, 20]);

      haptics.moved(15, 25);
      await tester.pump();

      expect(recorded, [Haptic.light]);
    });

    testWidgets('without boundaries only entries and ends tick', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const []);

      haptics.moved(10, 60);
      haptics.moved(60, 99);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.light]);
    });
  });
}
