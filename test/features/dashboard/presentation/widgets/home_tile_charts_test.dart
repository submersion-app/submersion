import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_tile_charts.dart';

const _scheme = ColorScheme.light();

/// The rounded boxes [chart] draws in a [width] by 24 box, in paint order,
/// each with its colour.
Future<List<({Rect rect, Color color})>> _boxes(
  WidgetTester tester,
  Widget chart, {
  double width = 120,
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: _scheme),
      home: Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: 24, child: chart),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boxes = <({Rect rect, Color color})>[];
  final finder = find.byType(chart.runtimeType);
  expect(
    finder,
    paints..everything((method, arguments) {
      if (method == #drawRRect) {
        boxes.add((
          rect: (arguments[0] as RRect).outerRect,
          color: (arguments[1] as Paint).color,
        ));
      }
      return true;
    }),
  );
  return boxes;
}

void main() {
  group('HomeBars', () {
    testWidgets('marks an empty slot with a faint stub when asked', (
      tester,
    ) async {
      const values = [0.0, 4.0, 0.0, 2.0];
      expect(await _boxes(tester, const HomeBars(values)), hasLength(2));

      final marked = await _boxes(
        tester,
        const HomeBars(values, markEmpty: true),
      );
      expect(marked, hasLength(4));
      expect(marked[0].rect.height, lessThan(marked[3].rect.height));
      expect(marked[0].rect.bottom, 24);
      expect(marked[0].color, isNot(marked[1].color));
    });

    testWidgets('a slot with one dive stands above an empty one', (
      tester,
    ) async {
      final bars = await _boxes(
        tester,
        const HomeBars([0, 1, 200], markEmpty: true),
      );
      expect(bars[1].rect.height, greaterThan(bars[0].rect.height));
    });

    testWidgets('hanging bars grow down from the top', (tester) async {
      final bars = await _boxes(
        tester,
        const HomeBars([10, 40], hanging: true),
      );
      expect(bars.map((b) => b.rect.top), everyElement(0));
      expect(bars[1].rect.bottom, 24);
      expect(bars[0].rect.bottom, 6);
    });
  });

  group('HomeDayStrip', () {
    testWidgets('draws every day, a dive day taller and in the accent', (
      tester,
    ) async {
      final days = [for (var i = 0; i < 30; i++) i == 3 || i == 29 ? 1 : 0];
      final marks = await _boxes(tester, HomeDayStrip(days));
      expect(marks, hasLength(30));
      expect(marks[3].rect.height, greaterThan(marks[4].rect.height));
      expect(marks[3].color, isSameColorAs(_scheme.primary));
      expect(marks[4].color, isNot(isSameColorAs(_scheme.primary)));
      // Oldest at the left, today at the right edge.
      expect(marks.first.rect.left, lessThan(marks.last.rect.left));
      expect(marks.last.rect.right, lessThanOrEqualTo(120));
    });

    testWidgets('reads oldest to newest left to right in every language', (
      tester,
    ) async {
      final marks = await _boxes(
        tester,
        const HomeDayStrip([1, 0, 0]),
        direction: TextDirection.rtl,
      );
      expect(marks.first.rect.left, lessThan(marks.last.rect.left));
      expect(marks.first.color, isSameColorAs(_scheme.primary));
    });

    testWidgets('draws nothing for no days', (tester) async {
      expect(await _boxes(tester, const HomeDayStrip([])), isEmpty);
    });
  });

  group('HomeTrack', () {
    testWidgets('fills its share from the reading side', (tester) async {
      final ltr = await _boxes(tester, const HomeTrack(0.25));
      expect(ltr, hasLength(2));
      expect(ltr[0].rect.width, 120);
      expect(
        ltr[1].rect,
        Rect.fromLTRB(0, ltr[0].rect.top, 30, ltr[0].rect.bottom),
      );

      final rtl = await _boxes(
        tester,
        const HomeTrack(0.25),
        direction: TextDirection.rtl,
      );
      expect(rtl[1].rect.right, 120);
      expect(rtl[1].rect.width, 30);
    });

    testWidgets('a share too small to see still shows, none does not', (
      tester,
    ) async {
      final one = await _boxes(tester, const HomeTrack(1 / 4000));
      expect(one[1].rect.width, greaterThanOrEqualTo(2));
      expect(await _boxes(tester, const HomeTrack(0)), hasLength(1));
    });

    testWidgets('its marker stands on the fill\'s end, inside the box', (
      tester,
    ) async {
      final mid = await _boxes(tester, const HomeTrack(0.5, marker: true));
      expect(mid.last.rect.center.dx, 60);
      expect(mid.last.rect.height, greaterThan(mid.first.rect.height));
      for (final f in [0.0, 1.0]) {
        final end = await _boxes(tester, HomeTrack(f, marker: true));
        expect(end.last.rect.left, greaterThanOrEqualTo(0));
        expect(end.last.rect.right, lessThanOrEqualTo(120));
      }
    });
  });
}
