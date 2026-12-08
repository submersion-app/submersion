import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/trend_aggregation.dart';
import 'package:submersion/features/insights/presentation/widgets/dive_trend_chart.dart';
import 'package:submersion/features/insights/presentation/widgets/dive_trend_chart_input.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

List<TrendDataPoint> series(int n) => List.generate(
  n,
  (i) => TrendDataPoint(
    date: DateTime.utc(2024, 1, 1).add(Duration(days: i * 7)),
    value: 10.0 + i % 5,
  ),
);

Widget host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

double minX(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data.minX;

Future<void> zoomIn(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('trend-c-zoom-in')));
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('trend-c-zoom-in')));
  await tester.pump();
}

void main() {
  Widget chart() => host(DiveTrendChart(chartId: 'c', points: series(60)));

  testWidgets('a horizontal wheel pans a zoomed chart', (tester) async {
    await tester.pumpWidget(chart());
    await zoomIn(tester);
    final before = minX(tester);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final centre = tester.getCenter(find.byType(LineChart));
    await tester.sendEventToBinding(pointer.hover(centre));
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pump();

    expect(minX(tester), greaterThan(before));
  });

  testWidgets('shift+wheel pans instead of zooming', (tester) async {
    await tester.pumpWidget(chart());
    await zoomIn(tester);
    final before = minX(tester);
    final beforeSpan =
        tester.widget<LineChart>(find.byType(LineChart)).data.maxX - before;

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final centre = tester.getCenter(find.byType(LineChart));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(pointer.hover(centre));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(data.minX, greaterThan(before));
    expect(data.maxX - data.minX, closeTo(beforeSpan, 1));
  });

  testWidgets('a trackpad sideways swipe pans', (tester) async {
    await tester.pumpWidget(chart());
    await zoomIn(tester);
    final before = minX(tester);

    final pointer = TestPointer(2, PointerDeviceKind.trackpad);
    final centre = tester.getCenter(find.byType(LineChart));
    await tester.sendEventToBinding(pointer.panZoomStart(centre));
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(centre, pan: const Offset(-80, 0)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());
    await tester.pump();

    expect(minX(tester), greaterThan(before));
  });

  testWidgets('arrow keys pan once the chart has focus', (tester) async {
    await tester.pumpWidget(chart());
    await zoomIn(tester);
    final before = minX(tester);

    await tester.tap(find.byType(LineChart), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final afterRight = minX(tester);
    expect(afterRight, greaterThan(before));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(minX(tester), lessThan(afterRight));
  });

  group('scroll-to-zoom stays inside the plot (issue #5478)', () {
    double span(WidgetTester tester) {
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      return data.maxX - data.minX;
    }

    Rect layer(WidgetTester tester) =>
        tester.getRect(find.byType(TrendChartInputLayer));

    /// The centre of a value tick label, left of the plot: the middle one,
    /// since only a painted label is hit-testable in that gutter and the
    /// lowest one is clipped by the date axis.
    Offset valueAxisLabel(WidgetTester tester, {double nameGutter = 0}) {
      final gutterRight =
          layer(tester).left + trendChartPlotInsets.left + nameGutter;
      final texts = find.descendant(
        of: find.byType(LineChart),
        matching: find.byType(Text),
      );
      final labels = [
        for (var i = 0; i < texts.evaluate().length; i++)
          tester.getCenter(texts.at(i)),
      ].where((at) => at.dx < gutterRight && at.dx > gutterRight - 50).toList();
      expect(labels, isNotEmpty, reason: 'no value tick label found');
      return labels[labels.length ~/ 2];
    }

    Future<void> wheelIn(WidgetTester tester, Offset at) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(at));
      for (var i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
        await tester.pump();
      }
    }

    Future<void> trackpadScroll(WidgetTester tester, Offset at) async {
      final pointer = TestPointer(2, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pointer.panZoomStart(at));
      for (var i = 1; i <= 3; i++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(at, pan: Offset(0, 40.0 * i)),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();
    }

    testWidgets('the wheel zooms over the plot', (tester) async {
      await tester.pumpWidget(chart());
      final full = span(tester);

      await wheelIn(tester, tester.getCenter(find.byType(LineChart)));

      expect(span(tester), lessThan(full));
    });

    testWidgets('the wheel does not zoom over the value axis', (tester) async {
      await tester.pumpWidget(chart());
      final full = span(tester);
      await wheelIn(tester, valueAxisLabel(tester));

      expect(span(tester), full);
    });

    testWidgets('the wheel does not zoom over the date axis', (tester) async {
      await tester.pumpWidget(chart());
      final full = span(tester);
      final r = layer(tester);

      await wheelIn(tester, Offset(r.center.dx, r.bottom - 10));

      expect(span(tester), full);
    });

    testWidgets('the wheel does not zoom over a value axis name', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DiveTrendChart(chartId: 'c', points: series(60), yAxisLabel: 'min'),
        ),
      );
      final full = span(tester);
      // The axis name sits in its own 20 px gutter left of the tick labels.
      await wheelIn(tester, tester.getCenter(find.text('min')));

      expect(span(tester), full);
    });

    testWidgets('the wheel does not zoom over tick labels moved right by '
        'a value axis name', (tester) async {
      await tester.pumpWidget(
        host(
          DiveTrendChart(chartId: 'c', points: series(60), yAxisLabel: 'min'),
        ),
      );
      final full = span(tester);

      // Just inside the tick gutter's right edge, past where it would end
      // without the name gutter.
      final label = valueAxisLabel(tester, nameGutter: 20);
      final gutterRight = layer(tester).left + trendChartPlotInsets.left + 20;
      await wheelIn(tester, Offset(gutterRight - 3, label.dy));

      expect(span(tester), full);
    });

    testWidgets('a trackpad scroll does not zoom over the value axis', (
      tester,
    ) async {
      await tester.pumpWidget(chart());
      final full = span(tester);
      await trackpadScroll(tester, valueAxisLabel(tester));

      expect(span(tester), full);
    });

    /// The chart at the top of a scrolling page, as on Insights.
    Future<ScrollController> pumpInPage(WidgetTester tester) async {
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            controller: page,
            child: Column(
              children: [
                DiveTrendChart(chartId: 'c', points: series(60)),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      return page;
    }

    testWidgets('the wheel down over an unzoomed plot scrolls the page', (
      tester,
    ) async {
      final page = await pumpInPage(tester);
      final full = span(tester);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(LineChart))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();

      expect(span(tester), full);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('fingers up over an unzoomed plot scroll the page', (
      tester,
    ) async {
      final page = await pumpInPage(tester);
      final full = span(tester);

      final pointer = TestPointer(2, PointerDeviceKind.trackpad);
      final at = tester.getCenter(find.byType(LineChart));
      await tester.sendEventToBinding(pointer.panZoomStart(at));
      for (var i = 1; i <= 3; i++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(at, pan: Offset(0, -40.0 * i)),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pumpAndSettle();

      expect(span(tester), full);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('the wheel over the plot zooms without scrolling the page', (
      tester,
    ) async {
      final page = await pumpInPage(tester);
      final full = span(tester);
      page.jumpTo(50);
      await tester.pump();

      await wheelIn(tester, tester.getCenter(find.byType(LineChart)));

      expect(span(tester), lessThan(full));
      expect(page.offset, 50);
    });

    testWidgets('a trackpad scroll zooms over the plot', (tester) async {
      await tester.pumpWidget(chart());
      final full = span(tester);

      await trackpadScroll(tester, tester.getCenter(find.byType(LineChart)));

      expect(span(tester), lessThan(full));
    });
  });

  testWidgets('arrow keys do nothing on an unzoomed chart', (tester) async {
    await tester.pumpWidget(chart());
    final before = minX(tester);
    await tester.tap(find.byType(LineChart), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(minX(tester), before);
  });
}
