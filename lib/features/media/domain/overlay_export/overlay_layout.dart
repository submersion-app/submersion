import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';

/// Where an export's overlay layers sit on its output [frame] (issue
/// #5143). The layers are the viewer's own widgets, laid out in logical
/// pixels; on the frame, a logical pixel is [scale] output pixels, so the
/// overlay takes the same share of the frame at 720p as at 4K.
class OverlayLayout {
  OverlayLayout(this.frame, this.size)
    : scale = frame.shortestSide / referenceShortSide * size.factor;

  /// The frame's short side in logical pixels at medium size: the face
  /// (300 logical wide) then spans about two fifths of the short side, and
  /// a species pill stays readable on a phone screen.
  static const double referenceShortSide = 720;

  /// How far in from the frame's edges a placed layer stays, in logical
  /// pixels, as the viewer's draggable face.
  static const double inset = 12;

  final Size frame;
  final OverlaySize size;

  /// Output pixels per logical pixel.
  final double scale;

  /// The rect, in output pixels, of a layer [logicalSize] at [fraction] of
  /// its movable range: (0, 0) the inset top-left corner, (1, 1) the inset
  /// bottom-right. A layer larger than the frame stays at the top-left.
  Rect place(Offset fraction, Size logicalSize) {
    final w = logicalSize.width * scale;
    final h = logicalSize.height * scale;
    final pad = inset * scale;
    final rangeX = math.max(0.0, frame.width - 2 * pad - w);
    final rangeY = math.max(0.0, frame.height - 2 * pad - h);
    return Rect.fromLTWH(
      pad + fraction.dx.clamp(0.0, 1.0) * rangeX,
      pad + fraction.dy.clamp(0.0, 1.0) * rangeY,
      w,
      h,
    );
  }

  /// The fraction whose [place] puts a layer [logicalSize]'s top-left
  /// corner at [topLeft] (output pixels), clamped to the range.
  Offset fractionOf(Offset topLeft, Size logicalSize) {
    final pad = inset * scale;
    final rangeX = frame.width - 2 * pad - logicalSize.width * scale;
    final rangeY = frame.height - 2 * pad - logicalSize.height * scale;
    double along(double at, double range) =>
        range <= 0 ? 0 : ((at - pad) / range).clamp(0.0, 1.0);
    return Offset(along(topLeft.dx, rangeX), along(topLeft.dy, rangeY));
  }
}
