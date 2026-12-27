import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_measure_tracker.dart';

/// Draws a measured line over the scene (issue #6221), its points numbered.
/// Dragging a point moves it: [onMove] is told its index and the screen point
/// it is dragged to. Belongs inside the camera's input, as the markers do.
class LakeMeasureLayer extends StatelessWidget {
  const LakeMeasureLayer({
    super.key,
    required this.onScreen,
    required this.onMove,
  });

  final ValueListenable<LakeMeasureOnScreen> onScreen;
  final void Function(int index, Offset to) onMove;

  @override
  Widget build(BuildContext context) {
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
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: onScreen,
          builder: (context, measure, _) => Stack(
            children: [
              for (final (i, at) in measure.points.indexed)
                if (at != null)
                  Positioned(
                    key: ValueKey('lakeMeasurePoint_$i'),
                    left: at.dx - _Point.touchSize / 2,
                    top: at.dy - _Point.touchSize / 2,
                    child: _Point(index: i, at: at, onMove: onMove),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One measured point: a numbered dot, with room for a finger around it.
class _Point extends StatefulWidget {
  const _Point({required this.index, required this.at, required this.onMove});

  final int index;
  final Offset at;
  final void Function(int index, Offset to) onMove;

  static const double touchSize = 40;
  static const double _dotSize = 22;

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
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          _PointDrag: GestureRecognizerFactoryWithHandlers<_PointDrag>(
            _PointDrag.new,
            (drag) => drag
              ..onStart = ((_) => _to = widget.at)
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
              width: _Point._dotSize,
              height: _Point._dotSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onPrimary, width: 2),
              ),
              child: FittedBox(
                child: Text(
                  '${widget.index + 1}',
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: scheme.onPrimary),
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

/// Paints the line of a [LakeMeasureOnScreen] and the spot looked up on it.
class LakeMeasureLinePainter extends CustomPainter {
  const LakeMeasureLinePainter(
    this.measure, {
    required this.color,
    required this.casing,
  });

  final LakeMeasureOnScreen measure;
  final Color color;

  /// Edges the line, so it stands out from any ground.
  final Color casing;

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
    canvas
      ..clipRect(Offset.zero & size)
      ..drawPath(path, stroke(casing, 5))
      ..drawPath(path, stroke(color, 3));
    if (measure.cursor case final cursor?) {
      canvas
        ..drawCircle(cursor, 7, Paint()..color = casing)
        ..drawCircle(cursor, 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(LakeMeasureLinePainter old) =>
      old.measure != measure || old.color != color || old.casing != casing;
}
