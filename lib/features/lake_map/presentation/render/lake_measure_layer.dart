import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_figure.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_tracker.dart';

/// Draws a measured line over the scene (issue #6221), its points numbered,
/// with the straight ways and the size of every section. Dragging a point
/// moves it: [onMove] is told its index and the screen point it is dragged
/// to, [onMoveLevel] the same for its spot on the level line. Belongs inside
/// the camera's input, as the markers do.
class LakeMeasureLayer extends ConsumerWidget {
  const LakeMeasureLayer({
    super.key,
    required this.onScreen,
    required this.onMove,
    required this.onMoveLevel,
    this.onTakeLevel,
  });

  final ValueListenable<LakeMeasureOnScreen> onScreen;
  final void Function(int index, Offset to) onMove;
  final void Function(int index, Offset to) onMoveLevel;

  /// A spot of the level line was taken and may now be moved.
  final VoidCallback? onTakeLevel;

  /// How far a spot of the level line is from its point before it can be
  /// taken on its own.
  static const double _apart = 28;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final scheme = Theme.of(context).colorScheme;
    // The terrain is dark in either theme, so the lighter one is the line.
    final light = scheme.brightness == Brightness.light;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: ValueListenableBuilder(
            valueListenable: onScreen,
            builder: (context, measure, _) => CustomPaint(
              painter: LakeMeasureLinePainter(
                measure,
                color: light ? scheme.onPrimary : scheme.primary,
                casing: light ? scheme.primary : scheme.onPrimary,
                labels: lakeSectionLabels(measure.profile, units),
                text:
                    (Theme.of(context).textTheme.labelSmall ??
                            const TextStyle())
                        .copyWith(color: scheme.onSurface),
                plate: scheme.surface.withValues(alpha: 0.85),
                textScaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: onScreen,
          builder: (context, measure, _) => Stack(
            children: [
              if (measure.points.length > 1)
                for (final (i, at) in measure.levels.indexed)
                  if ((at, measure.points[i]) case (final at?, final point?))
                    Positioned(
                      key: ValueKey('lakeMeasureLevel_$i'),
                      left: at.dx - _Point.touchSize / 2,
                      top: at.dy - _Point.touchSize / 2,
                      // Kept in place, or a drag that brings it to its point
                      // would end there.
                      child: IgnorePointer(
                        ignoring: (at - point).distance < _apart,
                        child: Visibility.maintain(
                          visible: (at - point).distance >= _apart,
                          child: _Point(
                            at: at,
                            index: i,
                            onMove: onMoveLevel,
                            onTake: onTakeLevel,
                          ),
                        ),
                      ),
                    ),
              for (final (i, at) in measure.points.indexed)
                if (at != null)
                  Positioned(
                    key: ValueKey('lakeMeasurePoint_$i'),
                    left: at.dx - _Point.touchSize / 2,
                    top: at.dy - _Point.touchSize / 2,
                    child: _Point(
                      index: i,
                      at: at,
                      onMove: onMove,
                      numbered: true,
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One measured point, or its spot on the level line, which has no number: a
/// dot with room for a finger around it.
class _Point extends StatefulWidget {
  const _Point({
    required this.index,
    required this.at,
    required this.onMove,
    this.onTake,
    this.numbered = false,
  });

  final int index;
  final Offset at;
  final void Function(int index, Offset to) onMove;
  final VoidCallback? onTake;
  final bool numbered;

  static const double touchSize = 40;
  static const double dotSize = 22;
  static const double _plainSize = 14;

  @override
  State<_Point> createState() => _PointState();
}

class _PointState extends State<_Point> {
  /// Where the drag has carried the point. Kept apart from where it is drawn,
  /// which follows the terrain and stays behind over the sky.
  Offset _to = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = widget.numbered ? _Point.dotSize : _Point._plainSize;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          _PointDrag: GestureRecognizerFactoryWithHandlers<_PointDrag>(
            _PointDrag.new,
            (drag) => drag
              ..onStart = (_) {
                _to = widget.at;
                widget.onTake?.call();
              }
              ..onUpdate = (details) {
                _to += details.delta;
                widget.onMove(widget.index, _to);
              },
          ),
        },
        child: SizedBox.square(
          dimension: _Point.touchSize,
          child: Center(
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onPrimary, width: 2),
              ),
              child: !widget.numbered
                  ? null
                  : FittedBox(
                      child: Text(
                        '${widget.index + 1}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A drag that belongs to the point from the first touch on: neither the
/// camera nor a page that scrolls may take it.
class _PointDrag extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Paints the line of a [LakeMeasureOnScreen], the straight ways with the size
/// of each section, and the spot looked up on the line.
class LakeMeasureLinePainter extends CustomPainter {
  const LakeMeasureLinePainter(
    this.measure, {
    required this.color,
    required this.casing,
    required this.labels,
    required this.text,
    required this.plate,
    required this.textScaler,
  });

  final LakeMeasureOnScreen measure;
  final Color color;

  /// Edges the straight ways, so they stand out from any ground.
  final Color casing;
  final List<LakeSectionLabels> labels;
  final TextStyle text;
  final Color plate;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    // A spot close beside the camera projects far outside the view.
    final reach = (Offset.zero & size).inflate(size.longestSide * 4);
    final path = Path();
    var drawing = false;
    for (final at in measure.line) {
      if (at == null || !reach.contains(at)) {
        drawing = false;
      } else if (drawing) {
        path.lineTo(at.dx, at.dy);
      } else {
        path.moveTo(at.dx, at.dy);
        drawing = true;
      }
    }
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Offset? near(Offset? at) => at != null && reach.contains(at) ? at : null;
    final figure = LakeMeasureFigure(
      points: [for (final p in measure.points) near(p)],
      levels: [for (final l in measure.levels) near(l)],
    );
    canvas.clipRect(Offset.zero & size);
    if (measure.levels.length == measure.points.length) {
      figure
        ..paintFill(canvas, color.withValues(alpha: 0.25))
        ..paintLines(canvas, casing, 3)
        ..paintLines(canvas, color, 1.5);
    }
    canvas
      ..drawPath(path, stroke(AppColors.measuredBedEdge, 6))
      ..drawPath(path, stroke(AppColors.measuredBed, 3.5));
    if (measure.levels.length == measure.points.length) {
      figure.paintLabels(
        canvas,
        labels,
        LakeLabelPlacer(
          area: Offset.zero & size,
          style: text,
          plate: plate,
          textScaler: textScaler,
          taken: [
            for (final p in figure.points.followedBy(figure.levels).nonNulls)
              Rect.fromCircle(center: p, radius: _Point.dotSize / 2),
          ],
        ),
        beside: true,
      );
    }
    if (measure.cursor case final cursor?) {
      canvas
        ..drawCircle(cursor, 7, Paint()..color = casing)
        ..drawCircle(cursor, 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(LakeMeasureLinePainter old) =>
      old.measure != measure ||
      old.color != color ||
      old.casing != casing ||
      !listEquals(old.labels, labels) ||
      old.text != text ||
      old.plate != plate ||
      old.textScaler != textScaler;
}
