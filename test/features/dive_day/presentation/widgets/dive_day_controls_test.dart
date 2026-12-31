import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_choice_tile.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    ),
  );
}

/// The Dive day page's big controls (#6052).
void main() {
  group('DiveDayActionButton', () {
    testWidgets('the primary is at least 160 tall and a quarter of the '
        'screen', (tester) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Entered water',
          icon: Icons.scuba_diving,
          onPressed: () async {},
        ),
      );
      final size = tester.getSize(find.byType(DiveDayActionButton));
      expect(size.height, greaterThanOrEqualTo(844 / 4));
      expect(size.width, 390 - 32);

      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Entered water',
          icon: Icons.scuba_diving,
          onPressed: () async {},
        ),
        size: const Size(844, 390),
      );
      expect(
        tester.getSize(find.byType(DiveDayActionButton)).height,
        greaterThanOrEqualTo(kDiveDayPrimaryMinHeight),
      );
    });

    testWidgets('a secondary is at least 64 tall', (tester) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'End dive day',
          icon: Icons.stop,
          primary: false,
          onPressed: () async {},
        ),
      );
      final height = tester.getSize(find.byType(DiveDayActionButton)).height;
      expect(height, greaterThanOrEqualTo(kDiveDaySecondaryMinHeight));
      expect(height, lessThan(kDiveDayPrimaryMinHeight));
    });

    testWidgets('a second tap while the first is running does nothing', (
      tester,
    ) async {
      final running = Completer<void>();
      var calls = 0;
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Entered water',
          icon: Icons.scuba_diving,
          onPressed: () {
            calls++;
            return running.future;
          },
        ),
      );

      await tester.tap(find.text('Entered water'));
      await tester.pump();
      await tester.tap(find.text('Entered water'));
      await tester.pump();
      expect(calls, 1);

      running.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entered water'));
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('a press that throws is logged, never left unhandled, and '
        'leaves the button usable', (tester) async {
      var calls = 0;
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Surfaced',
          icon: Icons.arrow_upward,
          onPressed: () async {
            calls++;
            if (calls == 1) throw StateError('write failed');
          },
        ),
      );

      await tester.tap(find.text('Surfaced'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Surfaced'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets('without a callback it is disabled and ignores taps', (
      tester,
    ) async {
      await _pump(
        tester,
        const DiveDayActionButton(
          label: 'Entered water',
          icon: Icons.scuba_diving,
          onPressed: null,
        ),
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Entered water'), warnIfMissed: false);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the label and caption take the colour of the button, not of '
        'the page', (tester) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Entered water',
          caption: 'Up for 42 min',
          icon: Icons.scuba_diving,
          onPressed: () async {},
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(DiveDayActionButton)),
      ).colorScheme;
      Color? colorOf(String text) => tester
          .renderObject<RenderParagraph>(find.text(text))
          .text
          .style!
          .color;

      expect(colorOf('Entered water'), scheme.onPrimary);
      expect(colorOf('Up for 42 min'), scheme.onPrimary);
      expect(scheme.onPrimary, isNot(scheme.onSurface));
    });

    testWidgets('a secondary label takes the colour of its button', (
      tester,
    ) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'End dive day',
          icon: Icons.stop,
          primary: false,
          onPressed: () async {},
        ),
      );
      final scheme = Theme.of(
        tester.element(find.byType(DiveDayActionButton)),
      ).colorScheme;

      expect(
        tester
            .renderObject<RenderParagraph>(find.text('End dive day'))
            .text
            .style!
            .color,
        scheme.onSecondaryContainer,
      );
    });

    testWidgets('a caption sits under the label', (tester) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Entered water',
          caption: 'Up for 42 min',
          icon: Icons.scuba_diving,
          onPressed: () async {},
        ),
      );
      expect(find.text('Up for 42 min'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Up for 42 min')).dy,
        greaterThan(tester.getTopLeft(find.text('Entered water')).dy),
      );
    });

    testWidgets('at text scale 2 a long label wraps without overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        DiveDayActionButton(
          label: 'Ins Wasser gegangen und abgetaucht',
          caption: 'Seit 42 Minuten an der Oberfläche',
          icon: Icons.scuba_diving,
          onPressed: () async {},
        ),
        size: const Size(320, 568),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('DiveDayChoiceTile', () {
    testWidgets('is at least 96 tall and calls back on a tap', (tester) async {
      var taps = 0;
      await _pump(
        tester,
        DiveDayChoiceTile(
          label: 'Good',
          caption: '15 to 30 m',
          selected: false,
          onTap: () => taps++,
        ),
      );
      expect(
        tester.getSize(find.byType(DiveDayChoiceTile)).height,
        greaterThanOrEqualTo(kDiveDayTileMinHeight),
      );
      await tester.tap(find.text('Good'));
      expect(taps, 1);
      expect(find.text('15 to 30 m'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('selected shows a check and says so to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        DiveDayChoiceTile(label: 'Good', selected: true, onTap: () {}),
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(DiveDayChoiceTile)),
        isSemantics(isSelected: true, isButton: true, label: 'Good'),
      );
      handle.dispose();
    });

    testWidgets('at text scale 2 a long label wraps without overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 130,
          child: DiveDayChoiceTile(
            label: 'Ausgezeichnet',
            caption: '30 m oder mehr',
            selected: true,
            onTap: () {},
          ),
        ),
        size: const Size(320, 568),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
