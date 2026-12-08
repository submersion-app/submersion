import 'dart:math' as math;

import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// A point of the route sketch in metres: x east, y north.
typedef SketchPoint = ({double x, double y});

/// Maps sketch metres to a drawing area, x right and y down from its
/// top-left corner.
class SketchFrame {
  final double _scale;
  final double _dx;
  final double _dy;
  final double _minX;
  final double _maxY;

  const SketchFrame._(this._scale, this._dx, this._dy, this._minX, this._maxY);

  ({double x, double y}) map(SketchPoint p) =>
      (x: _dx + (p.x - _minX) * _scale, y: _dy + (_maxY - p.y) * _scale);
}

/// One passage as the sketch draws it.
class SketchPassage {
  final int index;
  final SketchPoint from;
  final SketchPoint to;

  /// Whether the exit from the end of the way in runs through it.
  final bool onExit;

  /// Whether the drawing follows a compass heading the diver entered.
  final bool byHeading;

  const SketchPassage({
    required this.index,
    required this.from,
    required this.to,
    required this.onExit,
    required this.byHeading,
  });
}

/// The plan view of an overhead route (issue #5534, D18): where every node
/// and passage lies, the exit marked, and the point the team turns.
class OverheadSketch {
  /// Node name to position; the entrance is at the origin.
  final Map<String, SketchPoint> nodes;
  final List<SketchPassage> passages;

  /// Where the team is when it turns; null without a way in.
  final SketchPoint? turnPoint;

  /// Whether every passage carries a heading, so the drawing is to scale
  /// rather than schematic.
  final bool toScale;

  const OverheadSketch({
    required this.nodes,
    required this.passages,
    required this.turnPoint,
    required this.toScale,
  });

  bool get isEmpty => passages.isEmpty;

  /// Fits the drawing into [width] by [height] with [margin] kept free on
  /// every side, north up and the aspect kept. A straight route gets some
  /// extent across it so it is not drawn on the frame's edge.
  SketchFrame fit(double width, double height, double margin) {
    final points = [...nodes.values, ?turnPoint];
    if (points.isEmpty) {
      return SketchFrame._(1, margin, margin, 0, 0);
    }
    var minX = points.map((p) => p.x).reduce(math.min);
    var maxX = points.map((p) => p.x).reduce(math.max);
    var minY = points.map((p) => p.y).reduce(math.min);
    var maxY = points.map((p) => p.y).reduce(math.max);
    final span = math.max(maxX - minX, maxY - minY);
    final least = math.max(span * 0.2, 1.0);
    if (maxX - minX < least) {
      final mid = (maxX + minX) / 2;
      minX = mid - least / 2;
      maxX = mid + least / 2;
    }
    if (maxY - minY < least) {
      final mid = (maxY + minY) / 2;
      minY = mid - least / 2;
      maxY = mid + least / 2;
    }
    final w = math.max(width - 2 * margin, 1.0);
    final h = math.max(height - 2 * margin, 1.0);
    final scale = math.min(w / (maxX - minX), h / (maxY - minY));
    return SketchFrame._(
      scale,
      margin + (w - (maxX - minX) * scale) / 2,
      margin + (h - (maxY - minY) * scale) / 2,
      minX,
      maxY,
    );
  }

  /// Lays out [route]. A passage with a heading is drawn along it. Without
  /// one, a passage the exit runs through continues the direction the team
  /// arrived from, and any other passage leaving a node turns off by a right
  /// angle, alternating sides. A passage back to a node already drawn is
  /// drawn to that node.
  /// [turnSeconds] marks the team's turn along the way in.
  static OverheadSketch layout(OverheadRoute route, {int? turnSeconds}) {
    final pace = route.paceMpm;
    final nodes = <String, SketchPoint>{overheadEntranceNode: (x: 0, y: 0)};
    // The direction, degrees from north, the team arrived at each node in.
    final arrival = <String, double>{overheadEntranceNode: 180};
    final leaving = <String, int>{};
    final exitIndices = {for (final s in route.exitSteps) s.passage.index};
    final drawn = <SketchPassage>[];

    for (final passage in route.passages) {
      final from = nodes[passage.fromNode] ?? (x: 0.0, y: 0.0);
      final heading = passage.info.headingDeg;
      final onExit = exitIndices.contains(passage.index);
      final base = arrival[passage.fromNode] ?? 180;
      // The main line, which the exit follows, carries straight on; side
      // passages turn off it by a right angle, alternating sides.
      var turn = 0.0;
      if (!onExit) {
        final count = leaving[passage.fromNode] ?? 0;
        leaving[passage.fromNode] = count + 1;
        turn = count.isEven ? 90.0 : -90.0;
      }
      final direction = heading ?? (base + turn) % 360;
      final existing = nodes[passage.toNode];
      final SketchPoint to;
      if (existing != null) {
        to = existing;
      } else {
        final length = math.max(passage.lengthMeters(pace), 1.0);
        final radians = direction * math.pi / 180;
        to = (
          x: from.x + length * math.sin(radians),
          y: from.y + length * math.cos(radians),
        );
        nodes[passage.toNode] = to;
        arrival[passage.toNode] = direction;
      }
      drawn.add(
        SketchPassage(
          index: passage.index,
          from: from,
          to: to,
          onExit: onExit,
          byHeading: heading != null,
        ),
      );
    }

    return OverheadSketch(
      nodes: nodes,
      passages: drawn,
      turnPoint: _pointAt(route, nodes, turnSeconds ?? route.wayInSeconds),
      toScale:
          route.passages.isNotEmpty &&
          route.passages.every((p) => p.info.headingDeg != null),
    );
  }

  static SketchPoint? _pointAt(
    OverheadRoute route,
    Map<String, SketchPoint> nodes,
    int seconds,
  ) {
    if (route.wayIn.isEmpty) return null;
    final clamped = seconds.clamp(0, route.wayInSeconds);
    final piece = route.wayIn.firstWhere(
      (p) => clamped <= p.endSeconds,
      orElse: () => route.wayIn.last,
    );
    final step = piece.step;
    final start = nodes[step.startNode];
    final end = nodes[step.endNode];
    if (start == null || end == null) return null;
    final total = piece.stepTotalSeconds;
    final along = total <= 0
        ? 1.0
        : ((piece.stepOffsetSeconds + clamped - piece.startSeconds) / total)
              .clamp(0.0, 1.0);
    return (
      x: start.x + (end.x - start.x) * along,
      y: start.y + (end.y - start.y) * along,
    );
  }
}
