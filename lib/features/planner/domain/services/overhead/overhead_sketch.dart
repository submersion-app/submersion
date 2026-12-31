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

  /// The nodes it joins, in the direction it was first swum, for reading
  /// the route out.
  final String fromNode;
  final String toNode;

  /// Corners drawn between [from] and [to]. A passage that leads back to
  /// the junction it left would otherwise be a line of no length: it is
  /// drawn as a loop through these.
  final List<SketchPoint> via;

  const SketchPassage({
    required this.index,
    required this.from,
    required this.to,
    required this.onExit,
    required this.byHeading,
    required this.fromNode,
    required this.toNode,
    this.via = const [],
  });

  /// The drawn line, [from] to [to] through [via].
  List<SketchPoint> get points => [from, ...via, to];
}

/// A point [length] metres from [from] towards [degrees] from north.
SketchPoint _towards(SketchPoint from, double degrees, double length) {
  final radians = degrees * math.pi / 180;
  return (
    x: from.x + length * math.sin(radians),
    y: from.y + length * math.cos(radians),
  );
}

/// The point [along] (0 to 1) of the way down the line through [points].
SketchPoint _alongLine(List<SketchPoint> points, double along) {
  double dist(SketchPoint a, SketchPoint b) =>
      math.sqrt(math.pow(b.x - a.x, 2) + math.pow(b.y - a.y, 2));
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += dist(points[i - 1], points[i]);
  }
  if (total <= 0) return points.last;
  var left = total * along;
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1];
    final b = points[i];
    final d = dist(a, b);
    if (left <= d && d > 0) {
      final t = left / d;
      return (x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t);
    }
    left -= d;
  }
  return points.last;
}

/// The plan view of an overhead route (issue #5534, D18): where every node
/// and passage lies, the exit marked, and the point the team turns.
class OverheadSketch {
  /// Node name to position; the entrance is at the origin.
  final Map<String, SketchPoint> nodes;
  final List<SketchPassage> passages;

  /// Where the team is when it turns; null without a way in.
  final SketchPoint? turnPoint;

  /// The index of the passage the team turns in; null without a way in.
  final int? turnPassageIndex;

  /// Whether every passage carries a heading and is drawn as entered, so
  /// the drawing is to scale rather than schematic. A passage the layout
  /// has to bend, to meet a junction its heading and length miss or to
  /// loop back to where it left, makes it schematic.
  final bool toScale;

  /// Whether a passage is drawn bent, to meet a junction its heading and
  /// length miss or to loop back to where it left, so the drawing cannot be
  /// to scale whatever headings it has.
  final bool bentToFit;

  const OverheadSketch({
    required this.nodes,
    required this.passages,
    required this.turnPoint,
    required this.toScale,
    this.turnPassageIndex,
    this.bentToFit = false,
  });

  bool get isEmpty => passages.isEmpty;

  /// Fits the drawing into [width] by [height] with [margin] kept free on
  /// every side, north up and the aspect kept. A straight route gets some
  /// extent across it so it is not drawn on the frame's edge.
  SketchFrame fit(double width, double height, double margin) {
    final points = [
      ...nodes.values,
      for (final p in passages) ...p.via,
      ?turnPoint,
    ];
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
  /// drawn to that node; one back to the junction it left is drawn as a
  /// loop out along its direction and back.
  /// [turnSeconds] marks the team's turn along the way in.
  static OverheadSketch layout(OverheadRoute route, {int? turnSeconds}) {
    final pace = route.paceMpm;
    final nodes = <String, SketchPoint>{overheadEntranceNode: (x: 0, y: 0)};
    // The direction, degrees from north, the team arrived at each node in.
    final arrival = <String, double>{overheadEntranceNode: 180};
    final leaving = <String, int>{};
    final exitIndices = {for (final s in route.exitSteps) s.passage.index};
    final drawn = <SketchPassage>[];
    // Whether every passage swum is drawn where its heading and length put
    // it: a circuit that does not close, or a loop, is bent to fit.
    var asEntered = true;
    // How long each drawn passage is between the nodes it joins, metres,
    // to measure a circuit a closing passage completes.
    final drawnLengths = <({String a, String b, double length})>[];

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
      final length = math.max(passage.lengthMeters(pace), 1.0);
      final existing = nodes[passage.toNode];
      final SketchPoint to;
      var via = const <SketchPoint>[];
      final swum = passage.legs.isNotEmpty;
      if (passage.toNode == passage.fromNode) {
        if (swum) asEntered = false;
        // A loop: out along its direction and back, its three sides about
        // as long as the passage.
        to = from;
        via = [
          _towards(from, direction - 30, length / 3),
          _towards(from, direction + 30, length / 3),
        ];
      } else if (existing != null) {
        to = existing;
        if (swum &&
            !_meets(
              _towards(from, direction, length),
              existing,
              length: length,
              rest: _pathLength(drawnLengths, passage.toNode, passage.fromNode),
            )) {
          asEntered = false;
        }
      } else {
        to = _towards(from, direction, length);
        nodes[passage.toNode] = to;
        arrival[passage.toNode] = direction;
      }
      if (passage.toNode != passage.fromNode) {
        drawnLengths.add((
          a: passage.fromNode,
          b: passage.toNode,
          length: length,
        ));
      }
      drawn.add(
        SketchPassage(
          index: passage.index,
          from: from,
          to: to,
          onExit: onExit,
          byHeading: heading != null,
          via: via,
          fromNode: passage.fromNode,
          toNode: passage.toNode,
        ),
      );
    }

    // Without a heading on every passage the drawing picks directions of
    // its own, so a circuit missing its junction says nothing about the
    // diver's headings: the note asks for headings instead.
    final headed = route.passages.every(
      (p) => p.legs.isEmpty || p.info.headingDeg != null,
    );
    final turnAt = turnSeconds ?? route.wayInSeconds;
    return OverheadSketch(
      nodes: nodes,
      passages: drawn,
      turnPoint: _pointAt(route, drawn, turnAt),
      turnPassageIndex: _pieceAt(route, turnAt)?.step.passage.index,
      bentToFit: headed && !asEntered,
      // A passage with nothing swum in it, between two markers after one
      // segment, has no heading to give and no length to draw.
      toScale:
          asEntered && headed && route.passages.any((p) => p.legs.isNotEmpty),
    );
  }

  /// Whether a passage of [length] metres whose heading ends at [drawnEnd]
  /// meets [node] closely enough to count as drawn to scale, [rest] metres
  /// being the way round the circuit it closes. Headings and lengths from a
  /// pace are estimates whose errors add up round a circuit, so it closes
  /// within a quarter of the passage, a tenth of the whole circuit or
  /// [_closeMeters], whichever is most.
  static bool _meets(
    SketchPoint drawnEnd,
    SketchPoint node, {
    required double length,
    required double rest,
  }) {
    final miss = math.sqrt(
      math.pow(drawnEnd.x - node.x, 2) + math.pow(drawnEnd.y - node.y, 2),
    );
    final circuit = rest.isFinite ? length + rest : length;
    return miss <= [_closeMeters, length / 4, circuit / 10].reduce(math.max);
  }

  /// The shortest way from [from] to [to] along [edges], metres; infinite
  /// when they do not join.
  static double _pathLength(
    List<({String a, String b, double length})> edges,
    String from,
    String to,
  ) {
    final best = <String, double>{from: 0};
    final done = <String>{};
    while (true) {
      String? node;
      for (final MapEntry(:key, :value) in best.entries) {
        if (done.contains(key)) continue;
        if (node == null || value < best[node]!) node = key;
      }
      if (node == null) return double.infinity;
      if (node == to) return best[node]!;
      done.add(node);
      for (final e in edges) {
        final next = e.a == node ? e.b : (e.b == node ? e.a : null);
        if (next == null || done.contains(next)) continue;
        final via = best[node]! + e.length;
        if (via < (best[next] ?? double.infinity)) best[next] = via;
      }
    }
  }

  /// The least a circuit may miss its junction by and stay to scale, metres.
  static const _closeMeters = 5.0;

  /// The piece of the way in the team is on at [seconds]; null without one.
  static WayInPiece? _pieceAt(OverheadRoute route, int seconds) {
    if (route.wayIn.isEmpty) return null;
    final clamped = seconds.clamp(0, route.wayInSeconds);
    return route.wayIn.firstWhere(
      (p) => clamped <= p.endSeconds,
      orElse: () => route.wayIn.last,
    );
  }

  static SketchPoint? _pointAt(
    OverheadRoute route,
    List<SketchPassage> drawn,
    int seconds,
  ) {
    final piece = _pieceAt(route, seconds);
    if (piece == null) return null;
    final clamped = seconds.clamp(0, route.wayInSeconds);
    final step = piece.step;
    final passage = drawn
        .where((p) => p.index == step.passage.index)
        .firstOrNull;
    if (passage == null) return null;
    final total = piece.stepTotalSeconds;
    final along = total <= 0
        ? 1.0
        : ((piece.stepOffsetSeconds + clamped - piece.startSeconds) / total)
              .clamp(0.0, 1.0);
    final line = step.forward ? passage.points : passage.points.reversed;
    return _alongLine(line.toList(), along);
  }
}
