import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The level line's dash, and the gap after each, in logical pixels.
const double kTrimLevelDash = 4;

/// Paints the dashed level line both trim views draw (issues #5028, #5902):
/// 1 px dashes of [kTrimLevelDash], each followed by a gap as long, from
/// [fromX] to [toX] at height [y]. The last dash stops at [toX].
void paintTrimLevelLine(
  Canvas canvas, {
  required double y,
  required double fromX,
  required double toX,
  required Color color,
}) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1;
  for (var x = fromX; x < toX; x += kTrimLevelDash * 2) {
    canvas.drawLine(
      Offset(x, y),
      Offset(math.min(x + kTrimLevelDash, toX), y),
      paint,
    );
  }
}
