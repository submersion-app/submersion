import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_share_ring.dart';

/// The sweep of each arc the ring paints, in order, after the track.
List<double> _sweeps(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(HomeShareRing),
      matching: find.byType(CustomPaint),
    ),
  );
  final canvas = _RecordingCanvas();
  paint.painter!.paint(canvas, const Size(64, 64));
  return canvas.sweeps.skip(1).toList();
}

class _RecordingCanvas implements Canvas {
  final sweeps = <double>[];

  @override
  void drawArc(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint paint,
  ) => sweeps.add(sweepAngle);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets('each arc is its own share of the whole circle', (tester) async {
    // The top three of four segments: 30% sits outside them.
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeShareRing(
          fractions: [0.4, 0.2, 0.1],
          colors: [Colors.red, Colors.green, Colors.blue],
        ),
      ),
    );
    final sweeps = _sweeps(tester);
    expect(sweeps[0], closeTo(2 * math.pi * 0.4, 1e-9));
    expect(sweeps[1], closeTo(2 * math.pi * 0.2, 1e-9));
    expect(sweeps[2], closeTo(2 * math.pi * 0.1, 1e-9));
  });

  testWidgets('shares past a whole circle are scaled to fit it', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeShareRing(
          fractions: [0.8, 0.4],
          colors: [Colors.red, Colors.green],
        ),
      ),
    );
    final total = _sweeps(tester).reduce((a, b) => a + b);
    expect(total, closeTo(2 * math.pi, 1e-9));
  });
}
