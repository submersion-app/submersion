import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A small donut of shares, one arc per fraction in its colour, starting at
/// twelve o'clock. Unlabelled: the rows beside it carry the names and
/// numbers, so the ring is never the only carrier of a value.
class HomeShareRing extends StatelessWidget {
  final List<double> fractions;
  final List<Color> colors;
  final double size;

  const HomeShareRing({
    required this.fractions,
    required this.colors,
    this.size = 64,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          fractions,
          colors,
          Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  final List<double> fractions;
  final List<Color> colors;
  final Color track;

  _RingPainter(this.fractions, this.colors, this.track);

  static const double _stroke = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    // Each arc is its share of the whole circle, so segments left out of
    // the ring (beyond the top three) show as the track. Only shares that
    // add past a whole circle are scaled down to fit it.
    final sum = fractions.fold<double>(0, (a, b) => a + b);
    if (sum <= 0) return;
    final scale = sum > 1 ? 1 / sum : 1.0;
    var start = -math.pi / 2;
    for (var i = 0; i < fractions.length && i < colors.length; i++) {
      final sweep = 2 * math.pi * fractions[i] * scale;
      canvas.drawArc(rect, start, sweep, false, paint..color = colors[i]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      !listEquals(old.fractions, fractions) ||
      !listEquals(old.colors, colors) ||
      old.track != track;
}
