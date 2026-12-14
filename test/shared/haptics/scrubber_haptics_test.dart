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

    testWidgets('each entry within a bucket pulses', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(11, 12);
      now += ScrubberHaptics.entryGap;
      haptics.moved(12, 13);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.light]);
    });

    testWidgets('a fast drag pulses instead of buzzing', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      // Nine entries in 90 ms: a pulse at 0, 40 and 80 ms, the rest dropped.
      for (var slot = 20; slot < 29; slot++) {
        haptics.moved(slot, slot + 1);
        now += const Duration(milliseconds: 10);
      }
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.light, Haptic.light]);
    });

    testWidgets('crossing a boundary gives a firm detent, either way', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += ScrubberHaptics.boundaryGap;
      haptics.moved(10, 9);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.vibrate]);
    });

    testWidgets('the pulse pauses after a detent', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += const Duration(milliseconds: 60);
      haptics.moved(10, 11);
      now = ScrubberHaptics.detentHold;
      haptics.moved(11, 12);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.light]);
    });

    testWidgets('a boundary right after an entry pulse still detents', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(8, 9);
      now += const Duration(milliseconds: 20);
      haptics.moved(9, 10);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.vibrate]);
    });

    /// Moves the finger at [speed] logical pixels a second for 100 ms.
    void fingerAt(ScrubberHaptics haptics, double speed) {
      haptics.dragged(0);
      now += const Duration(milliseconds: 100);
      haptics.dragged(speed / 10);
    }

    testWidgets('boundaries closer than their gap pulse instead', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);
      fingerAt(haptics, 1000);

      haptics.moved(9, 10);
      now += const Duration(milliseconds: 60);
      haptics.moved(19, 20);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.light]);
    });

    testWidgets('a fast finger keeps the pulse running through a detent', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);
      fingerAt(haptics, ScrubberHaptics.fastSpeed * 2);

      haptics.moved(9, 10);
      now += ScrubberHaptics.entryGap;
      haptics.moved(10, 11);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.light]);
    });

    testWidgets('a slow finger pauses the pulse after a detent', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);
      fingerAt(haptics, ScrubberHaptics.fastSpeed / 2);

      haptics.moved(9, 10);
      now += ScrubberHaptics.entryGap;
      haptics.moved(10, 11);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });

    testWidgets('slowing down brings the pause back', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);
      fingerAt(haptics, ScrubberHaptics.fastSpeed * 2);
      // Smoothed: a few slow samples pull the speed below the line.
      for (var i = 0; i < 5; i++) {
        fingerAt(haptics, ScrubberHaptics.fastSpeed / 4);
      }

      haptics.moved(9, 10);
      now += ScrubberHaptics.entryGap;
      haptics.moved(10, 11);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });

    testWidgets('updates within one frame add up rather than spike', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      // Ten pixels at once, then nothing for a second: a slow finger, not
      // ten pixels in no time.
      haptics.dragged(10);
      haptics.dragged(0);
      now += const Duration(seconds: 1);
      haptics.dragged(0);

      haptics.moved(9, 10);
      now += ScrubberHaptics.entryGap;
      haptics.moved(10, 11);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });

    testWidgets('a jump over several boundaries gives one detent', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(5, 35);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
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

      expect(recorded, [Haptic.vibrate, Haptic.vibrate, Haptic.vibrate]);
    });

    testWidgets('unsorted boundaries work too', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const [30, 10, 20]);

      haptics.moved(15, 25);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });

    testWidgets('without boundaries only entries and ends tick', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const []);

      haptics.moved(10, 60);
      haptics.moved(60, 99);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.vibrate]);
    });

    testWidgets('a finger trembling at an end detents once', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(97, 98);
      now += const Duration(seconds: 1);
      for (var i = 0; i < 5; i++) {
        haptics.moved(98, 99);
        now += const Duration(milliseconds: 16);
        haptics.moved(99, 98);
        now += const Duration(milliseconds: 16);
      }
      await tester.pump();

      expect(recorded.where((h) => h == Haptic.vibrate), hasLength(1));
    });

    testWidgets('leaving an end and coming back detents again', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(98, 99);
      now += const Duration(seconds: 1);
      haptics.moved(99, 95);
      now += const Duration(seconds: 1);
      haptics.moved(95, 99);
      await tester.pump();

      expect(recorded.where((h) => h == Haptic.vibrate), hasLength(2));
    });

    testWidgets('a list that grows mid-drag moves the end', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.track(boundaries: const [0, 10, 20, 30], lastSlot: 199);
      now += const Duration(seconds: 1);
      haptics.moved(98, 99);
      now += const Duration(seconds: 1);
      haptics.moved(198, 199);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.vibrate]);
    });

    testWidgets('new labels mid-drag move the boundaries', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.track(boundaries: const [0, 50], lastSlot: 99);
      haptics.moved(9, 10);
      now += const Duration(seconds: 1);
      haptics.moved(49, 50);
      await tester.pump();

      expect(recorded, [Haptic.light, Haptic.vibrate]);
    });

    testWidgets('a boundary dropped on a slow drag still pulses', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += const Duration(milliseconds: 60);
      haptics.moved(19, 20);
      await tester.pump();

      expect(recorded, [Haptic.vibrate, Haptic.light]);
    });

    testWidgets('after a pause a creeping finger is slow at once', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);
      fingerAt(haptics, 1000);
      // A second at rest, then one slow sample.
      now += const Duration(seconds: 1);
      haptics.dragged(3);

      haptics.moved(9, 10);
      now += ScrubberHaptics.entryGap;
      haptics.moved(10, 11);
      await tester.pump();

      expect(recorded, [Haptic.vibrate]);
    });
  });
}
