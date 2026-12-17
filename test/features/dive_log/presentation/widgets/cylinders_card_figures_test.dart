import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card_figures.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_figure.dart';

/// The width every figure column on the Cylinders card takes (issue #5805).
CylinderFigureLabels _labels({
  double? volume = 11.1,
  String used = 'Used 80 bar',
  String? nowReserve,
  String? waterReserve,
}) => (
  volumeLiters: volume,
  ratedPressure: 232,
  start: 'Start 210 bar',
  end: 'End 130 bar',
  used: used,
  nowReserve: nowReserve,
  waterReserve: waterReserve,
);

Future<BuildContext> _context(WidgetTester tester) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  return captured;
}

double _figure(BuildContext context, CylinderFigureLabels f) =>
    TankFigure.widthFor(
      context,
      volumeLiters: f.volumeLiters,
      startLabel: f.start,
      endLabel: f.end,
      usedLabel: f.used,
      nowLabelReserve: f.nowReserve,
    );

void main() {
  group('sharedFigureWidth', () {
    testWidgets('is the widest figure on the card', (tester) async {
      final context = await _context(tester);
      final small = _labels(volume: 3, used: 'Used 0 bar');
      final wide = _labels(used: 'Used 140 bar (estimated)');

      expect(sharedFigureWidth(context, [small, wide]), _figure(context, wide));
      expect(_figure(context, small), lessThan(_figure(context, wide)));
    });

    testWidgets('counts a cursor label another figure does not have', (
      tester,
    ) async {
      final context = await _context(tester);
      final plain = _labels();
      final cursor = _labels(nowReserve: 'Now 210 bar (estimated, long)');

      expect(
        sharedFigureWidth(context, [plain, cursor]),
        _figure(context, cursor),
      );
    });

    testWidgets('counts a Hydrotank water label wider than its figure', (
      tester,
    ) async {
      final context = await _context(tester);
      final water = _labels(
        volume: 3,
        waterReserve: 'Water 3.0 L, a label far wider than the figure',
      );

      final shared = sharedFigureWidth(context, [_labels(), water]);
      expect(shared, greaterThan(_figure(context, _labels())));
      expect(shared, greaterThan(_figure(context, water)));
    });

    testWidgets('is zero for a card without cylinders', (tester) async {
      final context = await _context(tester);

      expect(sharedFigureWidth(context, const []), 0);
    });
  });
}
