import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A compass rose lying level in the scene (issue #6220): it turns and tilts
/// with the camera, whose direction [heading] is. Tapping it calls [onTap],
/// which turns the view to the north; null where north is always up.
class LakeCompass extends StatelessWidget {
  const LakeCompass({super.key, required this.heading, this.onTap});

  final ValueListenable<LakeHeading?> heading;
  final VoidCallback? onTap;

  static const double size = 64;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final rose = ValueListenableBuilder<LakeHeading?>(
      valueListenable: heading,
      builder: (context, heading, _) => heading == null
          ? const SizedBox.shrink()
          : CustomPaint(
              key: const ValueKey('lakeCompassRose'),
              size: const Size.square(size),
              painter: LakeCompassPainter(
                heading: heading,
                plate: scheme.surface.withValues(alpha: 0.85),
                edge: scheme.outline,
                ink: scheme.onSurface,
                north: scheme.error,
                onNorth: scheme.onError,
              ),
            ),
    );
    final tap = onTap;
    if (tap == null) return IgnorePointer(child: ExcludeSemantics(child: rose));
    return Semantics(
      button: true,
      label: l10n.maps_compass_resetLabel,
      excludeSemantics: true,
      onTap: tap,
      child: Tooltip(
        message: l10n.maps_compass_resetTooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: MouseRegion(cursor: SystemMouseCursors.click, child: rose),
        ),
      ),
    );
  }
}

/// Paints the rose of [LakeCompass]: a plate with a rim, a star of four
/// points and the north in its own colour, all in one level plane.
class LakeCompassPainter extends CustomPainter {
  const LakeCompassPainter({
    required this.heading,
    required this.plate,
    required this.edge,
    required this.ink,
    required this.north,
    required this.onNorth,
  });

  final LakeHeading heading;
  final Color plate;
  final Color edge;
  final Color ink;
  final Color north;
  final Color onNorth;

  /// How thick the plate is, as a share of its radius.
  static const double _thickness = 0.16;
  static const double _badge = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - _badge;
    Offset at(double direction, double share) =>
        center + heading.roseOffset(direction) * (radius * share);

    final flat = math.sin(heading.roseTilt);
    final oval = Rect.fromCenter(
      center: center,
      width: radius * 2,
      height: radius * 2 * flat,
    );
    // The rim below the plate: the flatter it lies, the more of it shows.
    final drop = Offset(0, radius * _thickness * math.cos(heading.roseTilt));
    canvas
      ..drawOval(oval.shift(drop), Paint()..color = edge)
      ..drawOval(oval, Paint()..color = plate.withValues(alpha: 1))
      ..drawOval(
        oval,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );

    // Each point of the star has a light and a dark half, like a folded
    // sheet.
    for (var i = 0; i < 4; i++) {
      final direction = i * math.pi / 2;
      final color = i == 0 ? north : ink;
      for (final side in const [-1, 1]) {
        canvas.drawPath(
          Path()
            ..moveTo(center.dx, center.dy)
            ..lineTo(at(direction, 0.8).dx, at(direction, 0.8).dy)
            ..lineTo(
              at(direction + side * math.pi / 4, 0.24).dx,
              at(direction + side * math.pi / 4, 0.24).dy,
            )
            ..close(),
          Paint()..color = side < 0 ? color : color.withValues(alpha: 0.55),
        );
      }
    }

    // The letter faces the diver, or it could not be read at a low tilt.
    final spot = at(0, 1);
    canvas.drawCircle(spot, _badge, Paint()..color = north);
    final letter = TextPainter(
      text: TextSpan(
        text: 'N',
        style: TextStyle(
          color: onNorth,
          fontSize: _badge * 1.5,
          fontWeight: FontWeight.bold,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    letter.paint(canvas, spot - letter.size.center(Offset.zero));
    letter.dispose();
  }

  @override
  bool shouldRepaint(LakeCompassPainter old) =>
      old.heading != heading ||
      old.plate != plate ||
      old.edge != edge ||
      old.ink != ink ||
      old.north != north ||
      old.onNorth != onNorth;
}
