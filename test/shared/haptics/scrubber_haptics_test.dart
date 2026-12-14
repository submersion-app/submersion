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

    testWidgets('moving within one bucket stays silent', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(11, 15);
      haptics.moved(15, 19);
      await tester.pump();

      expect(recorded, isEmpty);
    });

    testWidgets('crossing a boundary ticks, in either direction', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += ScrubberHaptics.minGap;
      haptics.moved(10, 9);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection]);
    });

    testWidgets('a jump over several boundaries ticks once', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(5, 35);
      await tester.pump();

      expect(recorded, [Haptic.selection]);
    });

    testWidgets('ticks closer than the minimum gap are dropped', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      now += const Duration(milliseconds: 20);
      haptics.moved(19, 20);
      now += ScrubberHaptics.minGap;
      haptics.moved(29, 30);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection]);
    });

    testWidgets('reaching either end ticks, even inside the gap', (
      tester,
    ) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester);

      haptics.moved(9, 10);
      haptics.moved(50, 99);
      haptics.moved(99, 99);
      now += ScrubberHaptics.minGap;
      haptics.moved(3, 0);
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection, Haptic.selection]);
    });

    testWidgets('unsorted boundaries work too', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const [30, 10, 20]);

      haptics.moved(15, 25);
      await tester.pump();

      expect(recorded, [Haptic.selection]);
    });

    testWidgets('no boundaries leaves only the ends', (tester) async {
      final recorded = recordHaptics();
      final haptics = await scrubber(tester, boundaries: const []);

      haptics.moved(10, 60);
      haptics.moved(60, 99);
      await tester.pump();

      expect(recorded, [Haptic.selection]);
    });
  });
}
