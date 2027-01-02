import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_bars.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_player.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_strip.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';
import '../site_totals_override.dart';

/// The time slider under the Insights map (issue #6431).
void main() {
  DateTime day(int y, int m, [int d = 1]) => DateTime.utc(y, m, d);

  /// Twelve month steps, January to December 2019, 10 dives each but March,
  /// which has none.
  final year = [
    for (var m = 1; m <= 12; m++)
      if (m != 3) MapDiveDay(day(2019, m, 5), 10),
  ];

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<MapDiveDay>? days,
    StateProvider<List<MapDiveDay>>? live,
    FutureOr<List<SiteMapAggregate>> Function(Ref ref)? sites,
    double width = 600,
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...await getBaseOverrides(),
          mapDiveDaysReadProvider.overrideWith(
            (ref, diver) => live == null ? days ?? year : ref.watch(live),
          ),
          siteTotalsOverride(sites ?? (ref) => const []),
        ],
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Consumer(
            builder: (context, ref, _) {
              // The page draws the sites under the strip.
              ref.watch(siteMapAggregatesProvider);
              return const Align(
                alignment: Alignment.bottomCenter,
                child: MapTimeStrip(),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.byType(MapTimeStrip)));
  }

  String readout(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('insights_map_time_readout')))
      .data!;
  final slider = find.byType(RangeSlider);
  final play = find.byKey(const ValueKey('insights_map_time_play'));
  MapTimeRange? range(ProviderContainer c) =>
      c.read(insightsMapTimeRangeProvider);
  MapTimeRange months(int first, int last) => MapTimeRange(
    day(2019, first),
    DateTime.utc(2019, last + 1).subtract(const Duration(days: 1)),
  );

  /// Where the boundary before step [i] sits on the slider.
  Offset boundary(WidgetTester tester, int i, {int steps = 12}) {
    final box = tester.getRect(slider);
    const inset = kMapTimeTrackInset;
    return Offset(
      box.left + inset + (box.width - 2 * inset) * i / steps,
      box.center.dy,
    );
  }

  testWidgets('with no range it shows all time and every dive', (tester) async {
    await pump(tester);
    expect(readout(tester), 'All time \u2022 110 dives');
    expect(find.text('Jan 2019'), findsOneWidget);
    expect(find.text('Dec 2019'), findsOneWidget);
  });

  testWidgets('dragging a handle shows the pending range at once and sets it '
      'when the drag pauses', (tester) async {
    final c = await pump(tester);
    final gesture = await tester.startGesture(boundary(tester, 12));
    await gesture.moveTo(boundary(tester, 9));
    await tester.pump();
    await gesture.moveTo(boundary(tester, 6));
    await tester.pump();
    expect(readout(tester), 'Jan 2019 to Jun 2019 \u2022 50 of 110 dives');
    expect(range(c), isNull);

    await tester.pump(kMapTimeDragPause);
    expect(range(c), months(1, 6));

    await gesture.moveTo(boundary(tester, 7));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(range(c), months(1, 7), reason: 'letting go does not wait');
  });

  testWidgets('a single step reads as one date, and the handles never '
      'cross', (tester) async {
    final c = await pump(tester);
    final gesture = await tester.startGesture(boundary(tester, 12));
    await gesture.moveTo(boundary(tester, 6));
    await gesture.moveTo(boundary(tester, 0));
    await gesture.up();
    await tester.pump();
    expect(range(c), months(1, 1));
    expect(readout(tester), 'Jan 2019 \u2022 10 of 110 dives');
  });

  testWidgets('All time clears the range', (tester) async {
    final c = await pump(tester);
    c.read(insightsMapTimeRangeProvider.notifier).state = months(2, 4);
    await tester.pump();
    expect(readout(tester), startsWith('Feb 2019 to Apr 2019'));
    await tester.tap(find.byKey(const ValueKey('insights_map_time_allTime')));
    await tester.pump();
    expect(range(c), isNull);
    expect(readout(tester), startsWith('All time'));
  });

  testWidgets('the bars in the range are marked, the rest are not', (
    tester,
  ) async {
    final c = await pump(tester);
    c.read(insightsMapTimeRangeProvider.notifier).state = months(2, 4);
    await tester.pump();
    final bars = tester.widget<MapTimeBars>(find.byType(MapTimeBars));
    expect((bars.first, bars.last), (1, 3));
    expect(bars.dives, hasLength(12));
  });

  testWidgets('one day of diving disables the slider and Play', (tester) async {
    await pump(tester, days: [MapDiveDay(day(2019, 5), 3)]);
    expect(tester.widget<RangeSlider>(slider).onChanged, isNull);
    expect(tester.widget<IconButton>(play).onPressed, isNull);
    expect(readout(tester), 'All time \u2022 3 dives');
  });

  testWidgets('no dives says so', (tester) async {
    await pump(tester, days: const []);
    expect(find.text('No dives in this view'), findsOneWidget);
    expect(slider, findsNothing);
  });

  testWidgets('a failed read says so and offers a retry', (tester) async {
    var reads = 0;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          mapDiveDaysReadProvider.overrideWith((ref, diver) {
            if (reads++ == 0) throw StateError('unreadable');
            return year;
          }),
        ],
        child: const MapTimeStrip(),
      ),
    );
    await tester.pump();
    expect(find.text("Couldn't load this layer"), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(slider, findsOneWidget);
  });

  testWidgets('each handle says its date to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    final c = await pump(tester);
    c.read(insightsMapTimeRangeProvider.notifier).state = months(2, 4);
    await tester.pump();
    final format = tester
        .widget<RangeSlider>(slider)
        .semanticFormatterCallback!;
    expect(format(1), 'From Feb 2019');
    expect(format(4), 'To Apr 2019');
    handle.dispose();
  });

  testWidgets('the arrow keys move the focused handle one step', (
    tester,
  ) async {
    final c = await pump(tester);
    c.read(insightsMapTimeRangeProvider.notifier).state = months(3, 6);
    await tester.pump();
    // A tap by the right handle focuses it, as Tab would.
    await tester.tapAt(boundary(tester, 6));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(kMapTimeDragPause);
    expect(range(c), months(3, 7));
    await tester.tapAt(boundary(tester, 2));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(kMapTimeDragPause);
    expect(range(c), months(2, 7));
  });

  testWidgets('after the keys or a screen reader moved a handle, Play goes on '
      'from there', (tester) async {
    final handle = tester.ensureSemantics();
    final c = await pump(tester);
    c.read(insightsMapTimeRangeProvider.notifier).state = months(3, 6);
    await tester.pump();
    final play = find.byKey(const ValueKey('insights_map_time_play'));
    Future<void> playsOn(MapTimeRange from, List<MapTimeRange> steps) async {
      await tester.pump(kMapTimeDragPause);
      expect(range(c), from);
      await tester.tap(play);
      for (final to in steps) {
        await tester.pump(kMapTimePlayFloor);
        await tester.pump();
        expect(range(c), to);
      }
      if (find.byIcon(Icons.pause).evaluate().isNotEmpty) {
        await tester.tap(play);
        await tester.pump();
      }
    }

    await tester.tapAt(boundary(tester, 6));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await playsOn(months(3, 7), [months(4, 8), months(5, 9)]);

    // What a screen reader's "increase" on the right handle calls: a change
    // with no end.
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(4, 10));
    await playsOn(months(5, 10), [months(6, 11), months(7, 12)]);
    handle.dispose();
  });

  testWidgets('a track that shrinks under a moved handle does not break the '
      'strip', (tester) async {
    final days = StateProvider<List<MapDiveDay>>((ref) => year);
    final c = await pump(tester, live: days);
    await tester.tapAt(boundary(tester, 12));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    c.read(days.notifier).state = [year.first];
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(kMapTimeDragPause);
    expect(tester.takeException(), isNull);
    expect(range(c), isNull);
  });

  group('Play', () {
    Future<void> step(WidgetTester tester) async {
      await tester.pump(kMapTimePlayFloor);
      await tester.pump();
    }

    testWidgets('from all time it builds up from the first step to the last, '
        'then stops', (tester) async {
      final c = await pump(tester);
      await tester.tap(play);
      await tester.pump();
      expect(range(c), months(1, 1));
      await step(tester);
      expect(range(c), months(1, 2));
      for (var i = 0; i < 9; i++) {
        await step(tester);
      }
      expect(range(c), months(1, 11));
      await step(tester);
      expect(range(c), isNull, reason: 'the last step is all time');
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(range(c), isNull);
    });

    testWidgets('with the left handle moved in it slides the window at its '
        'length, and at the end starts over', (tester) async {
      final c = await pump(tester);
      c.read(insightsMapTimeRangeProvider.notifier).state = months(9, 11);
      await tester.pump();
      await tester.tap(play);
      await tester.pump();
      await step(tester);
      expect(range(c), months(10, 12));
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);

      await tester.tap(play);
      await tester.pump();
      expect(range(c), months(1, 3));
      await step(tester);
      expect(range(c), months(2, 4), reason: 'it still slides');
    });

    testWidgets('Pause holds the range, and Play goes on from there', (
      tester,
    ) async {
      final c = await pump(tester);
      await tester.tap(play);
      await tester.pump();
      await step(tester);
      await tester.tap(play);
      await tester.pump(const Duration(seconds: 3));
      expect(range(c), months(1, 2));
      await tester.tap(play);
      await step(tester);
      expect(range(c), months(1, 3));
    });

    testWidgets('a drag, All time and a range set from elsewhere each stop '
        'it', (tester) async {
      final c = await pump(tester);
      Future<void> stops(String what, Future<void> Function() act) async {
        c.read(insightsMapTimeRangeProvider.notifier).state = null;
        await tester.pump();
        await tester.tap(play);
        await tester.pump();
        await act();
        await tester.pump();
        final after = range(c);
        await tester.pump(const Duration(seconds: 3));
        expect(range(c), after, reason: what);
      }

      await stops('a drag', () async {
        final gesture = await tester.startGesture(boundary(tester, 1));
        await gesture.moveTo(boundary(tester, 4));
        await gesture.moveTo(boundary(tester, 5));
        await gesture.up();
      });
      await stops(
        'All time',
        () =>
            tester.tap(find.byKey(const ValueKey('insights_map_time_allTime'))),
      );
      await stops('elsewhere', () async {
        c.read(insightsMapTimeRangeProvider.notifier).state = months(4, 8);
      });
    });

    testWidgets('closing the strip leaves no timer running', (tester) async {
      await pump(tester);
      await tester.tap(play);
      await tester.pump();
      // A timer left behind fails the test when it ends.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a step waits for the sites of the one before', (tester) async {
      final gates = <Completer<List<SiteMapAggregate>>>[];
      final c = await pump(
        tester,
        sites: (ref) {
          ref.watch(insightsMapFilterProvider);
          final gate = Completer<List<SiteMapAggregate>>();
          gates.add(gate);
          return gate.future;
        },
      );
      gates.last.complete(const []);
      await tester.pump();
      await tester.tap(play);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(range(c), months(1, 1), reason: 'the sites are still loading');
      gates.last.complete(const []);
      await tester.pump();
      await tester.pump(kMapTimePlayFloor);
      await tester.pump();
      expect(range(c), months(1, 2));
    });
  });

  testWidgets('nothing overflows on a narrow phone at twice the text size, '
      'in any layout direction', (tester) async {
    for (final locale in const [Locale('en'), Locale('de'), Locale('ar')]) {
      final c = await pump(tester, width: 360, textScale: 2, locale: locale);
      c.read(insightsMapTimeRangeProvider.notifier).state = months(2, 11);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$locale');
    }
  });

  testWidgets('right to left, the first dive is at the right', (tester) async {
    final c = await pump(tester, locale: const Locale('ar'));
    final gesture = await tester.startGesture(boundary(tester, 0));
    await gesture.moveTo(boundary(tester, 3));
    await gesture.moveTo(boundary(tester, 6));
    await gesture.up();
    await tester.pump();
    expect(range(c), months(1, 6), reason: 'the last dive is at the left');
  });
}
