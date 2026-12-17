import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_bar_edge_axis.dart';

/// Every character six wide, so the tests can reason about widths.
double _measure(String text) => text.length * 6.0;

/// The 12 edges of 11 ten-metre bands, 0 to 110.
final _edges = [for (var e = 0; e <= 11; e++) '${e * 10}'];

void main() {
  group('edge label layout', () {
    test('a wide axis labels every edge, the unit on the last', () {
      final placed = homeBarEdgeLabels(
        labels: _edges,
        width: 1100,
        measure: _measure,
        unit: 'm',
      );
      expect(placed.map((p) => p.edge), List.generate(12, (e) => e));
      expect(placed.last.text, '110m');
      expect(placed.first.text, '0');
      // The end labels stay inside the axis rather than spilling past it.
      expect(placed.first.left, 0);
      expect(placed.last.left + _measure(placed.last.text), 1100);
      // An inner label is centred on its edge.
      expect(placed[5].left + _measure(placed[5].text) / 2, 500);
    });

    // Issue #5817: eleven bands on a phone left each label a column too
    // narrow for it, and every one was cut off.
    for (final width in [120.0, 200.0, 440.0]) {
      test('a ${width.round()} wide axis thins its labels so none collide', () {
        final placed = homeBarEdgeLabels(
          labels: _edges,
          width: width,
          measure: _measure,
          unit: 'm',
          minGap: 4,
        );
        expect(placed.length, greaterThan(1));
        expect(placed.first.edge, 0);
        // An even step from the first edge, so the labels read as a scale.
        final step = placed[1].edge - placed[0].edge;
        for (var i = 1; i < placed.length; i++) {
          expect(placed[i].edge - placed[i - 1].edge, step);
        }
        expect(placed.last.text, endsWith('m'));
        for (final p in placed) {
          expect(p.left, greaterThanOrEqualTo(0));
          expect(p.left + _measure(p.text), lessThanOrEqualTo(width));
        }
        for (var i = 1; i < placed.length; i++) {
          final prevRight = placed[i - 1].left + _measure(placed[i - 1].text);
          expect(placed[i].left - prevRight, greaterThanOrEqualTo(4));
        }
      });
    }

    test('the smallest step that fits is used', () {
      // 11 bands over 220: a slot of 20. Every label fits at a step of 1
      // but the last, "110m" (24 wide), which is pushed in from the right
      // end onto "100"; a step of 2 ends on "100m" and fits.
      final placed = homeBarEdgeLabels(
        labels: _edges,
        width: 220,
        measure: _measure,
        unit: 'm',
        minGap: 4,
      );
      expect(placed[1].edge - placed[0].edge, 2);
    });

    test('an edge with no label is skipped and never carries the unit', () {
      // An open-ended deepest band ("140m+") has no number at its far edge.
      final placed = homeBarEdgeLabels(
        labels: const ['0', '10', '20', ''],
        width: 300,
        measure: _measure,
        unit: 'm',
      );
      expect(placed.map((p) => p.edge), [0, 1, 2]);
      expect(placed.last.text, '20m');
    });

    test('an axis too narrow for two labels keeps the first', () {
      final placed = homeBarEdgeLabels(
        labels: _edges,
        width: 20,
        measure: _measure,
        unit: 'm',
        minGap: 4,
      );
      expect(placed.single.edge, 0);
      expect(placed.single.text, '0m');
    });

    test('no labels place nothing', () {
      expect(
        homeBarEdgeLabels(labels: const [], width: 300, measure: _measure),
        isEmpty,
      );
      expect(
        homeBarEdgeLabels(labels: _edges, width: 0, measure: _measure),
        isEmpty,
      );
      expect(
        homeBarEdgeLabels(
          labels: const ['', ''],
          width: 300,
          measure: _measure,
        ),
        isEmpty,
      );
    });

    test('a label wider than the axis starts at its left end', () {
      final placed = homeBarEdgeLabels(
        labels: const ['100', '110'],
        width: 10,
        measure: _measure,
        unit: 'm',
      );
      expect(placed.single.text, '100m');
      expect(placed.single.left, 0);
    });
  });

  testWidgets('the axis draws only the labels the layout places', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            // The Home panels' label size; with no Material above it the
            // text would otherwise take the 48-point fallback style.
            child: HomeBarEdgeAxis(
              labels: _edges,
              unit: 'm',
              style: const TextStyle(fontSize: 9),
            ),
          ),
        ),
      ),
    );
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();
    expect(texts.first, '0');
    expect(texts.length, lessThan(_edges.length));
    // Each drawn label is whole: none is wrapped or cut.
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      expect(paragraph.didExceedMaxLines, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  // With the system Bold Text setting on, Text draws its labels bold: they
  // must be measured bold too, or a step that fits at the regular weight
  // collides once drawn.
  for (final bold in [false, true]) {
    testWidgets('labels are measured as drawn with Bold Text '
        '${bold ? 'on' : 'off'}', (tester) async {
      late TextStyle measured;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(boldText: bold),
          child: Builder(
            builder: (context) {
              measured = homeChartMeasureStyle(
                context,
                const TextStyle(fontSize: 9),
              );
              return const SizedBox();
            },
          ),
        ),
      );
      expect(measured.fontSize, 9);
      expect(
        measured.fontWeight,
        bold ? FontWeight.bold : isNot(FontWeight.bold),
      );
    });
  }

  testWidgets('the edge numbers are not read on their own', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            child: HomeBarEdgeAxis(
              labels: _edges,
              unit: 'm',
              style: const TextStyle(fontSize: 9),
            ),
          ),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    expect(find.bySemanticsLabel('0'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the axis redraws when its edges change and copes with one', (
    tester,
  ) async {
    Widget axis(List<String> labels) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 200,
          child: HomeBarEdgeAxis(
            labels: labels,
            unit: 'm',
            style: const TextStyle(fontSize: 9),
          ),
        ),
      ),
    );
    await tester.pumpWidget(axis(_edges));
    await tester.pumpWidget(axis(const ['0', '10', '20']));
    expect(find.text('0'), findsOneWidget);
    expect(find.text('20m'), findsOneWidget);
    // A lone edge has no bars between it and another: nothing to draw.
    await tester.pumpWidget(axis(const ['0']));
    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
