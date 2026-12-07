import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A plan note where the chart draws it (issue #3533): [anchor] is its point
/// on the plot, held inside the plot so a note past the end of the dive
/// still shows at the edge; [pin] is the tag's box beside it.
class PlacedPlanAnnotation {
  const PlacedPlanAnnotation({
    required this.annotation,
    required this.anchor,
    required this.pin,
  });

  final PlanAnnotation annotation;
  final Offset anchor;
  final Rect pin;
}

/// Size of the icon inside a pin.
const planAnnotationIconSize = 12.0;

/// The widest a tag is drawn before it is cut short; the editor and the
/// Notes list show the whole tag.
const _maxTagWidth = 120.0;

/// Gap between a note's point and its pin, so the pin never covers the line.
const _pinGap = 6.0;

const _pinPadding = EdgeInsets.symmetric(
  horizontal: Spacing.s4,
  vertical: Spacing.s2,
);

/// Places [annotations] on the plot. Each pin sits above its point, or below
/// it near the top of the plot, and moves further out while it would cover
/// a pin already placed or one of the [avoid] boxes (the worst-case pill),
/// so notes close together stay readable.
List<PlacedPlanAnnotation> placePlanAnnotations({
  required List<PlanAnnotation> annotations,
  required PlanChartGeometry geometry,
  required TextStyle tagStyle,
  required TextDirection textDirection,
  List<Rect> avoid = const [],
}) {
  final plot = geometry.plotRect;
  final placed = <PlacedPlanAnnotation>[];
  for (final annotation in annotations) {
    final raw = geometry.toPixel(
      annotation.runtimeSeconds.toDouble(),
      annotation.depthMeters,
    );
    final anchor = Offset(
      raw.dx.clamp(plot.left, plot.right).toDouble(),
      raw.dy.clamp(plot.top, plot.bottom).toDouble(),
    );
    final size = planAnnotationPinSize(annotation.tag, tagStyle, textDirection);
    final left = (anchor.dx - size.width / 2)
        .clamp(plot.left, math.max(plot.left, plot.right - size.width))
        .toDouble();
    var top = anchor.dy - _pinGap - size.height;
    final step = size.height + Spacing.s2;
    final goesDown = top < plot.top;
    if (goesDown) top = anchor.dy + _pinGap;
    var pin = Rect.fromLTWH(left, top, size.width, size.height);
    for (var tries = 0; tries < 6; tries++) {
      if (!placed.any((p) => p.pin.overlaps(pin)) &&
          !avoid.any((r) => r.overlaps(pin))) {
        break;
      }
      final next = pin.shift(Offset(0, goesDown ? step : -step));
      if (next.top < plot.top || next.bottom > plot.bottom) break;
      pin = next;
    }
    placed.add(
      PlacedPlanAnnotation(annotation: annotation, anchor: anchor, pin: pin),
    );
  }
  return placed;
}

/// The size of the pin that shows [tag].
Size planAnnotationPinSize(
  String tag,
  TextStyle style,
  TextDirection textDirection,
) {
  final painter = TextPainter(
    text: TextSpan(text: tag, style: style),
    textDirection: textDirection,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: _maxTagWidth);
  final size = Size(
    _pinPadding.horizontal +
        planAnnotationIconSize +
        Spacing.s2 +
        painter.width +
        2,
    _pinPadding.vertical + math.max(planAnnotationIconSize, painter.height) + 2,
  );
  painter.dispose();
  return size;
}

/// The note under [position], or null: its pin, widened by [radius] to the
/// target a fingertip needs, or its point. The nearest wins.
int? hitTestPlanAnnotation(
  List<PlacedPlanAnnotation> placed,
  Offset position, {
  double radius = 8,
}) {
  int? best;
  var bestDistance = double.infinity;
  for (var i = 0; i < placed.length; i++) {
    final p = placed[i];
    final onPin = p.pin.inflate(radius).contains(position);
    final toAnchor = (p.anchor - position).distance;
    if (!onPin && toAnchor > radius) continue;
    final distance = onPin ? (p.pin.center - position).distance : toAnchor;
    if (distance < bestDistance) {
      best = i;
      bestDistance = distance;
    }
  }
  return best;
}

/// Draws the notes over the chart and gives each one to screen readers. It
/// takes no pointer input itself: the chart's own pointer handling
/// hit-tests the pins, as it does the warning markers.
class PlanAnnotationLayer extends StatelessWidget {
  const PlanAnnotationLayer({
    super.key,
    required this.placed,
    required this.palette,
    required this.units,
    required this.tagStyle,
    required this.onActivate,
  });

  final List<PlacedPlanAnnotation> placed;
  final PlanChartPalette palette;
  final UnitFormatter units;
  final TextStyle tagStyle;

  /// Called when a screen reader activates the note at this index; null
  /// when the plan is locked and its notes cannot be edited.
  final ValueChanged<int>? onActivate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final activate = onActivate;
    return Stack(
      key: const Key('planChartAnnotations'),
      children: [
        for (var i = 0; i < placed.length; i++) ...[
          Positioned(
            left: placed[i].anchor.dx - 3,
            top: placed[i].anchor.dy - 3,
            width: 6,
            height: 6,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.readoutText,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.backdrop),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: placed[i].pin,
            child: Semantics(
              button: activate != null,
              label: l10n.planAnnotation_chart_semantics(
                units.formatDepth(
                  placed[i].annotation.depthMeters,
                  decimals: 0,
                ),
                placed[i].annotation.tag,
                formatPlanRuntime(placed[i].annotation.runtimeSeconds),
              ),
              onTap: activate == null ? null : () => activate(i),
              child: ExcludeSemantics(
                child: _Pin(
                  key: ValueKey(
                    'planChartAnnotation_${placed[i].annotation.id}',
                  ),
                  annotation: placed[i].annotation,
                  palette: palette,
                  tagStyle: tagStyle,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({
    super.key,
    required this.annotation,
    required this.palette,
    required this.tagStyle,
  });

  final PlanAnnotation annotation;
  final PlanChartPalette palette;
  final TextStyle tagStyle;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.readoutBackground,
        borderRadius: BorderRadius.circular(Radii.r4),
        border: Border.all(color: palette.readoutBorder),
      ),
      child: Padding(
        padding: _pinPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              planAnnotationIconData(annotation.icon),
              size: planAnnotationIconSize,
              color: palette.readoutText,
            ),
            const SizedBox(width: Spacing.s2),
            Flexible(
              child: Text(
                annotation.tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tagStyle.copyWith(color: palette.readoutText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
