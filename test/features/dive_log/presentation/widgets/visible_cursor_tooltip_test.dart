import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_cursor_tooltip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visible_cursor_tooltip.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

final _card = find.byKey(const Key('visible_cursor_tooltip_card'));

List<DiveProfilePoint> _profile() => [
  for (var i = 0; i <= 60; i++)
    DiveProfilePoint(
      timestamp: i * 30,
      depth: i < 30 ? i * 1.0 : 60.0 - i,
      temperature: 20,
    ),
];

DiveProfileChart _chart({
  List<DiveProfilePoint>? profile,
  List<double>? ceiling,
}) => DiveProfileChart(
  ceilingCurve: ceiling,
  showCeiling: true,
  profile: profile ?? _profile(),
  tooltipPresentation: TooltipPresentation.nativeBubble,
);

/// The dive page's profile readout stays fully on screen at any scroll
/// position and with any number of metrics (issue #6322).
void main() {
  const appBarHeight = 56.0;
  const above = 500.0;

  Future<ScrollController> pumpPage(
    WidgetTester tester, {
    double header = above,
    List<DiveProfilePoint>? profile,
    List<double>? ceiling,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(toolbarHeight: appBarHeight),
            body: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  SizedBox(height: header),
                  SizedBox(
                    height: 300,
                    child: _chart(profile: profile, ceiling: ceiling),
                  ),
                  const SizedBox(height: 1500),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return scroll;
  }

  Future<TestGesture> hoverPlot(
    WidgetTester tester, {
    Offset offset = Offset.zero,
  }) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(LineChart)) + offset);
    await tester.pump();
    await tester.pump();
    return mouse;
  }

  /// Whether fl_chart is given a bubble to draw.
  bool drawsBubble(WidgetTester tester) {
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final bar = data.lineBarsData.first;
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(bar, 0, bar.spots[bar.spots.length ~/ 2]),
    ]);
    return items.single != null;
  }

  testWidgets('with room above the chart fl_chart draws its bubble there', (
    tester,
  ) async {
    await pumpPage(tester);
    await hoverPlot(tester);

    expect(find.byType(VisibleCursorTooltip), findsNothing);
    expect(drawsBubble(tester), isTrue);
  });

  testWidgets('scrolled to the top edge the readout moves beside the cursor, '
      'inside the page', (tester) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    await hoverPlot(tester);

    expect(drawsBubble(tester), isFalse);
    final card = tester.getRect(_card);
    expect(card.top, greaterThanOrEqualTo(appBarHeight));
    expect(
      card.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(LineChart)).bottom),
    );
    expect(card.left, greaterThanOrEqualTo(0));
    expect(card.right, lessThanOrEqualTo(400));
  });

  testWidgets('scrolling under a resting cursor moves the readout and back', (
    tester,
  ) async {
    final scroll = await pumpPage(tester, header: 220);
    // High in the plot, so the chart is still under the cursor afterwards.
    await hoverPlot(tester, offset: const Offset(0, -60));
    expect(_card, findsNothing);

    scroll.jumpTo(80);
    await tester.pump();
    await tester.pump();
    expect(_card, findsOneWidget);

    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(_card, findsNothing);
    expect(drawsBubble(tester), isTrue);
  });

  testWidgets('a chart moved without a scroll view, as the pinned copy is, '
      'moves the readout too', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final top = ValueNotifier(300.0);
    addTearDown(top.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ClipRect(
              child: ValueListenableBuilder(
                valueListenable: top,
                builder: (context, value, child) => Stack(
                  children: [
                    Positioned(
                      top: value,
                      left: 0,
                      right: 0,
                      height: 300,
                      child: child!,
                    ),
                  ],
                ),
                child: _chart(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await hoverPlot(tester, offset: const Offset(0, -60));
    expect(_card, findsNothing);

    top.value = 180;
    await tester.pump();
    await tester.pump();
    expect(_card, findsOneWidget);
  });

  testWidgets('a chart scrolled under a resting mouse shows its readout', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(200, 250));
    await tester.pump();
    expect(_card, findsNothing);

    // The chart's top edge meets the page's, so the bubble has no room.
    scroll.jumpTo(above);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_card, findsOneWidget);
  });

  testWidgets('the readout stays beside a resting mouse while the page '
      'scrolls the chart under it', (tester) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final mouse = await hoverPlot(tester, offset: const Offset(0, -20));
    final at = tester.getCenter(find.byType(LineChart)) + const Offset(0, -20);
    expect(tester.getRect(_card).top, closeTo(at.dy, 0.5));
    final left = tester.getRect(_card).left;

    for (final scrolled in [20.0, 50.0, 10.0]) {
      scroll.jumpTo(above + scrolled);
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(_card).top, closeTo(at.dy, 0.5));
      expect(tester.getRect(_card).left, closeTo(left, 0.5));
    }

    // Moved as far as the page was, the mouse is over the same spot of the
    // chart as at first; the card still goes with it.
    await mouse.moveBy(const Offset(0, -10));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(_card).top, closeTo(at.dy - 10, 0.5));
  });

  testWidgets('new data under a resting cursor keeps the readout', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    await hoverPlot(tester);
    expect(_card, findsOneWidget);

    // Another profile of the same dive, as when its analysis arrives.
    await pumpPage(tester);
    await tester.pump();
    expect(_card, findsOneWidget);
  });

  testWidgets('curves arriving under a resting cursor reach the readout', (
    tester,
  ) async {
    final profile = _profile();
    final scroll = await pumpPage(tester, profile: profile);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    await hoverPlot(tester);
    Finder ceiling() =>
        find.descendant(of: _card, matching: find.textContaining('7.7'));
    expect(ceiling(), findsNothing);

    await pumpPage(
      tester,
      profile: profile,
      ceiling: List.filled(profile.length, 7.7),
    );
    await tester.pump();
    expect(ceiling(), findsOneWidget);
  });

  testWidgets('a click keeps the readout while the mouse rests on the chart', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final mouse = await hoverPlot(tester);
    expect(_card, findsOneWidget);

    await mouse.down(tester.getCenter(find.byType(LineChart)));
    await tester.pump();
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(_card, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a click longer than the tap deadline keeps the readout', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final mouse = await hoverPlot(tester);
    expect(_card, findsOneWidget);

    await mouse.down(tester.getCenter(find.byType(LineChart)));
    await tester.pump(const Duration(milliseconds: 150));
    await mouse.up();
    await tester.pump();
    expect(_card, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a pinch ends the readout, whichever finger lifts first', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(LineChart));
    for (final firstLiftsFirst in [true, false]) {
      final first = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(_card, findsOneWidget);

      final second = await tester.startGesture(center + const Offset(60, 0));
      await tester.pump();
      await second.moveBy(const Offset(20, 0));
      await tester.pump();
      await tester.pump();
      expect(_card, findsNothing);

      await (firstLiftsFirst ? first : second).up();
      await tester.pump();
      await (firstLiftsFirst ? second : first).up();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(_card, findsNothing);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('lifting the finger ends the readout', (tester) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(LineChart)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(_card, findsOneWidget);

    await finger.up();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(_card, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the readout goes when the cursor leaves the chart', (
    tester,
  ) async {
    final scroll = await pumpPage(tester);
    scroll.jumpTo(above);
    await tester.pumpAndSettle();
    final mouse = await hoverPlot(tester);
    expect(_card, findsOneWidget);

    await mouse.moveTo(const Offset(200, 700));
    await tester.pump();
    await tester.pump();
    expect(_card, findsNothing);
  });

  testWidgets('many rows shrink to the visible part of the chart', (
    tester,
  ) async {
    const visible = Rect.fromLTRB(-50, 40, 350, 260);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: VisibleCursorTooltip(
              rows: [
                for (var i = 0; i < 40; i++)
                  TooltipRow(
                    label: 'Metric $i',
                    value: '$i',
                    bulletColor: Colors.blue,
                  ),
              ],
              cursorLocal: const Offset(150, 200),
              insets: (left: 30, top: 10, right: 30, bottom: 20),
              visible: visible,
            ),
          ),
        ),
      ),
    );

    final card = tester.getRect(_card);
    expect(card.top, greaterThanOrEqualTo(visible.top));
    expect(card.bottom, lessThanOrEqualTo(visible.bottom));
    expect(tester.takeException(), isNull);

    // Readable: the first rows, no smaller than the shared floor.
    expect(find.text('Metric 0'), findsOneWidget);
    expect(find.text('Metric 39'), findsNothing);
    expect(find.text('\u2026'), findsOneWidget);
    final row = tester.renderObject<RenderBox>(find.text('Metric 0'));
    final scale = row.getTransformTo(null).entry(0, 0);
    expect(scale * tooltipBaseFontSize, greaterThanOrEqualTo(8 - 0.01));
  });

  testWidgets('a long row is shortened rather than shrinking every row below '
      'the readable size', (tester) async {
    const label = 'Ceiling (DC) \u00b7 Shearwater Petrel 3 backup computer';
    for (final textScale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: const Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 300,
                child: VisibleCursorTooltip(
                  rows: [
                    TooltipRow(
                      label: 'Depth',
                      value: '28.0m',
                      bulletColor: Colors.blue,
                    ),
                    TooltipRow(
                      label: label,
                      value: '12.3m',
                      bulletColor: Colors.red,
                    ),
                  ],
                  cursorLocal: Offset(150, 100),
                  insets: (left: 45, top: 10, right: 49, bottom: 20),
                  visible: Rect.fromLTRB(0, 0, 300, 300),
                ),
              ),
            ),
          ),
        ),
      );

      final depth = tester.renderObject<RenderBox>(find.text('Depth'));
      final shown =
          depth.getTransformTo(null).entry(0, 0) *
          tooltipBaseFontSize *
          textScale;
      expect(shown, greaterThanOrEqualTo(8 - 0.01));
      final card = tester.getRect(_card);
      expect(card.left, greaterThanOrEqualTo(45));
      expect(card.right, lessThanOrEqualTo(300 - 49));
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(label))
            .didExceedMaxLines,
        isTrue,
      );
      // The value, which the row is there for, stays whole.
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('12.3m'))
            .didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the card is as wide as its rows and beside the cursor', (
    tester,
  ) async {
    Future<Rect> cardAt(double x, {String label = 'Depth'}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 700,
              height: 300,
              child: VisibleCursorTooltip(
                rows: [
                  TooltipRow(
                    label: label,
                    value: '28.0m',
                    bulletColor: Colors.blue,
                  ),
                ],
                cursorLocal: Offset(x, 100),
                insets: (left: 30, top: 10, right: 30, bottom: 20),
                visible: const Rect.fromLTRB(0, 0, 700, 300),
              ),
            ),
          ),
        ),
      );
      return tester.getRect(_card);
    }

    final short = await cardAt(100);
    expect(short.left, greaterThan(100));
    expect((await cardAt(650)).right, lessThan(650));

    final long = await cardAt(100, label: 'Diluent (Tx 15/55)');
    expect(long.width, greaterThan(short.width));
    // Nothing is elided: the whole row has its natural width.
    final label = tester.renderObject<RenderParagraph>(
      find.text('Diluent (Tx 15/55)'),
    );
    expect(label.didExceedMaxLines, isFalse);

    // Too long for the room right of the cursor by a little: it shrinks.
    final middle = 670 - long.width * 0.9;
    final shrunk = await cardAt(middle, label: 'Diluent (Tx 15/55)');
    expect(shrunk.overlaps(Rect.fromLTWH(middle, 0, 1, 300)), isFalse);
  });

  testWidgets('visibleBoundsOf reads the clips in the box\'s own coordinates', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ClipRect(
            child: SizedBox(
              width: 200,
              height: 100,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 30, 0, 0),
                child: SizedBox(key: key),
              ),
            ),
          ),
        ),
      ),
    );

    final box = key.currentContext!.findRenderObject()! as RenderBox;
    expect(visibleBoundsOf(box), const Rect.fromLTRB(-20, -30, 180, 70));
  });
}
