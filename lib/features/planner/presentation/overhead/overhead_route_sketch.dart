import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_passage_names.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The height of the route sketch in the planner: tall enough to tell side
/// passages apart on a phone, short enough to leave the segments in view.
const double _sketchHeight = 220;

/// A plan view of an overhead route (issue #5534, D18): the way in as a
/// solid line, the exit dashed over it, junctions by name, the entrance and
/// the turn. North is up when every passage carries a heading; otherwise the
/// drawing is schematic and says so.
///
/// With [spans], each passage's stretches of run time, the sketch takes part
/// in the plan's shared hover (#5540): pointing at a passage lights the
/// moments it is swum in the other views, and a passage lights up while the
/// pointer is on one of its moments there.
class OverheadRouteSketch extends ConsumerStatefulWidget {
  const OverheadRouteSketch({
    super.key,
    required this.sketch,
    this.spans = const {},
    this.pastTurn = false,
  });

  final OverheadSketch sketch;
  final Map<int, List<({int start, int end})>> spans;

  /// Whether the plan goes on past the turn its rule sets, said under the
  /// sketch next to the cross that marks it.
  final bool pastTurn;

  @override
  ConsumerState<OverheadRouteSketch> createState() =>
      _OverheadRouteSketchState();
}

/// How close, in logical pixels, the pointer must come to a passage's line
/// to point at it.
const double _hitDistance = 8;

/// The same for a finger, which covers more than a mouse pointer.
const double _touchHitDistance = 20;

class _OverheadRouteSketchState extends ConsumerState<OverheadRouteSketch> {
  // Read while mounted: dispose may not use ref.
  late final StateController<List<PlanHoverRange>?> _hover;

  /// Read fresh on each use: the pin provider is rebuilt on every plan
  /// edit, which disposes the controller it had.
  StateController<List<PlanHoverRange>?> get _pin =>
      ref.read(planPinnedRangeProvider.notifier);

  @override
  void initState() {
    super.initState();
    _hover = ref.read(planHoverRangeProvider.notifier);
  }

  /// A finger's tap pins the passage it lands on, or lets go off every
  /// passage: a touch screen has no hover.
  void _tap(TapUpDetails details, Size size) {
    if (!planPinsOnTap(details.kind)) return;
    final passage = _passageAt(
      details.localPosition,
      size,
      reach: _touchHitDistance,
    );
    final list = passage == null ? null : widget.spans[passage.index];
    if (list == null || list.isEmpty) {
      _pin.state = null;
    } else {
      togglePlanPin(_pin, list);
    }
  }

  /// The range this sketch set, so leaving clears only its own, and the
  /// passage it belongs to.
  List<PlanHoverRange>? _set;
  int? _setPassage;

  void _point(List<PlanHoverRange>? range, {int? passage}) {
    _setPassage = range == null ? null : passage;
    if (listEquals(range, _set)) return;
    if (range != null) {
      _hover.state = range;
    } else if (listEquals(_hover.state, _set)) {
      _hover.state = null;
    }
    _set = range;
  }

  @override
  void didUpdateWidget(OverheadRouteSketch oldWidget) {
    super.didUpdateWidget(oldWidget);
    final set = _set;
    final passage = _setPassage;
    if (set == null || passage == null) return;
    final now = widget.spans[passage];
    final next = now == null || now.isEmpty ? null : now;
    if (listEquals(next, set)) return;
    // An edit moved the passage's times under a resting pointer: point at
    // the new ones, as a row of the other views does. Deferred: a provider
    // cannot change while the tree is being rebuilt.
    _set = next;
    if (next == null) _setPassage = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && listEquals(_hover.state, set)) _hover.state = next;
    });
  }

  @override
  void dispose() {
    final range = _set;
    final hover = _hover;
    if (range != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hover.mounted && listEquals(hover.state, range)) {
          hover.state = null;
        }
      });
    }
    super.dispose();
  }

  /// The passage nearest [position] within [reach], or null.
  SketchPassage? _passageAt(
    Offset position,
    Size size, {
    double reach = _hitDistance,
  }) {
    final sketch = widget.sketch;
    if (sketch.isEmpty) return null;
    final frame = sketch.fit(
      size.width,
      size.height,
      OverheadSketchPainter.margin,
    );
    Offset at(SketchPoint p) {
      final m = frame.map(p);
      return Offset(m.x, m.y);
    }

    SketchPassage? best;
    var bestDistance = reach;
    for (final passage in sketch.passages) {
      final points = passage.points.map(at).toList();
      for (var i = 1; i < points.length; i++) {
        final d = _distanceToSegment(position, points[i - 1], points[i]);
        if (d <= bestDistance) {
          bestDistance = d;
          best = passage;
        }
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final sketch = widget.sketch;
    final spans = widget.spans;
    final range = ref.watch(planHoverRangeProvider);
    final scrub = ref.watch(scrubTimeProvider);
    final pinned = ref.watch(planPinnedRangeProvider);
    final highlighted = {
      for (final MapEntry(key: index, value: list) in spans.entries)
        if (planHoverHits(
          ranges: range,
          scrub: scrub,
          pinned: pinned,
          spans: list,
        ))
          index,
    };
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final status = StatusColors.of(context);
    final colors = SketchColors(
      wayIn: status.ok.accent,
      exit: status.alert.accent,
      node: theme.colorScheme.onSurface,
      label: theme.colorScheme.onSurface,
      turn: theme.colorScheme.primary,
      labelBackground: theme.colorScheme.surface.withValues(alpha: 0.85),
    );
    final legendStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      key: const Key('overheadRouteSketch'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _sketchHeight,
          child: Semantics(
            key: const Key('overheadSketchSemantics'),
            label: overheadSketchDescription(l10n, sketch),
            child: LayoutBuilder(
              builder: (context, constraints) => MouseRegion(
                onHover: spans.isEmpty
                    ? null
                    : (event) {
                        final passage = _passageAt(
                          event.localPosition,
                          constraints.biggest,
                        );
                        final list = passage == null
                            ? null
                            : spans[passage.index];
                        _point(
                          list == null || list.isEmpty ? null : list,
                          passage: passage?.index,
                        );
                      },
                onExit: (_) => _point(null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: spans.isEmpty
                      ? null
                      : (details) => _tap(details, constraints.biggest),
                  child: CustomPaint(
                    size: constraints.biggest,
                    painter: OverheadSketchPainter(
                      sketch: sketch,
                      colors: colors,
                      labelStyle:
                          theme.textTheme.labelSmall ?? const TextStyle(),
                      entranceLabel: l10n.plannerOverhead_sketch_entrance,
                      turnLabel: l10n.plannerOverhead_sketch_turn,
                      highlighted: highlighted,
                      highlightColor: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Spacing.s4),
        Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s4,
          children: [
            _LegendEntry(
              color: colors.wayIn,
              dashed: false,
              label: l10n.plannerOverhead_sketch_wayIn,
              style: legendStyle,
            ),
            _LegendEntry(
              color: colors.exit,
              dashed: true,
              label: l10n.plannerOverhead_sketch_exit,
              style: legendStyle,
            ),
            if (sketch.turnPoint != null)
              _LegendEntry(
                color: colors.turn,
                dashed: false,
                cross: true,
                label: l10n.plannerOverhead_sketch_turn,
                style: legendStyle,
              ),
          ],
        ),
        // The cross alone left divers guessing what it meant.
        if (sketch.turnPoint != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              l10n.plannerOverhead_sketch_turnHelp,
              key: const Key('overheadSketchTurnHelp'),
              style: legendStyle,
            ),
          ),
        if (widget.pastTurn)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              l10n.plannerOverhead_sketch_pastTurn,
              key: const Key('overheadSketchPastTurn'),
              style: legendStyle?.copyWith(color: status.alert.accent),
            ),
          ),
        if (!sketch.toScale)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              // Headings on every passage cannot help a drawing bent to
              // meet its junctions: say why it is schematic.
              sketch.bentToFit
                  ? l10n.plannerOverhead_sketch_schematicBent
                  : l10n.plannerOverhead_sketch_schematic,
              key: const Key('overheadSketchSchematic'),
              style: legendStyle,
            ),
          ),
      ],
    );
  }
}

/// What a screen reader says for [sketch]: its title, then each passage by
/// number and the nodes it joins, those on the exit marked, and the
/// passage the team turns in. One line each.
@visibleForTesting
String overheadSketchDescription(AppLocalizations l10n, OverheadSketch sketch) {
  String name(SketchPassage p) => overheadPassageLabel(
    l10n,
    index: p.index,
    fromNode: p.fromNode,
    toNode: p.toNode,
  );
  final turn = sketch.passages
      .where((p) => p.index == sketch.turnPassageIndex)
      .firstOrNull;
  return [
    l10n.plannerOverhead_sketch_title,
    for (final p in sketch.passages)
      p.onExit ? l10n.plannerOverhead_sketch_semanticsOnExit(name(p)) : name(p),
    if (turn != null) l10n.plannerOverhead_sketch_semanticsTurn(name(turn)),
  ].join('\n');
}

/// Where a label of [size] for the point [anchor] goes: beside it, on the
/// side that crosses the fewest [lines], covers none of [avoid] (marks and
/// labels already placed) and stays inside [bounds]. Right and above first,
/// as before, when every side is clear.
@visibleForTesting
Rect placeSketchLabel({
  required Offset anchor,
  required Size size,
  required Rect bounds,
  required List<(Offset, Offset)> lines,
  required List<Rect> avoid,
}) {
  final w = size.width;
  final h = size.height;
  final candidates = [
    Offset(8, -h - 4),
    const Offset(8, 4),
    Offset(-w - 8, -h - 4),
    Offset(-w - 8, 4),
    Offset(-w / 2, -h - 8),
    Offset(-w / 2, 8),
    Offset(10, -h / 2),
    Offset(-w - 10, -h / 2),
  ].map((o) => (anchor + o) & size);

  double score(Rect rect) {
    final box = rect.inflate(Spacing.s2);
    var s = 0.0;
    for (final (a, b) in lines) {
      if (_segmentHitsRect(a, b, box)) s += 10;
    }
    for (final other in avoid) {
      if (other.overlaps(box)) s += 20;
    }
    if (!bounds.contains(rect.topLeft) || !bounds.contains(rect.bottomRight)) {
      s += 50;
    }
    return s;
  }

  Rect? best;
  var bestScore = double.infinity;
  for (final rect in candidates) {
    final s = score(rect);
    if (s < bestScore) {
      best = rect;
      bestScore = s;
    }
  }
  return best!;
}

/// Whether the line from [a] to [b] runs through [rect].
bool _segmentHitsRect(Offset a, Offset b, Rect rect) {
  if (rect.contains(a) || rect.contains(b)) return true;
  final length = (b - a).distance;
  final steps = math.max(1, (length / 2).ceil());
  for (var i = 1; i < steps; i++) {
    if (rect.contains(Offset.lerp(a, b, i / steps)!)) return true;
  }
  return false;
}

/// The distance from [p] to the line from [a] to [b].
double _distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final lengthSquared = ab.distanceSquared;
  if (lengthSquared == 0) return (p - a).distance;
  final ap = p - a;
  final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / lengthSquared).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    required this.color,
    required this.dashed,
    required this.label,
    required this.style,
    this.cross = false,
  });

  final Color color;
  final bool dashed;

  /// Draws the turn's cross instead of a line.
  final bool cross;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: Spacing.s24,
        height: Spacing.s8,
        child: CustomPaint(
          painter: _LinePainter(color: color, dashed: dashed, cross: cross),
        ),
      ),
      const SizedBox(width: Spacing.s4),
      Text(label, style: style),
    ],
  );
}

class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.color,
    required this.dashed,
    this.cross = false,
  });

  final Color color;
  final bool dashed;
  final bool cross;

  @override
  void paint(Canvas canvas, Size size) {
    if (cross) {
      // The turn's cross as the sketch draws it, a little smaller.
      final c = size.center(Offset.zero);
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2;
      canvas.drawLine(c + const Offset(-4, -4), c + const Offset(4, 4), paint);
      canvas.drawLine(c + const Offset(-4, 4), c + const Offset(4, -4), paint);
      return;
    }
    final y = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = dashed ? _exitStroke : _wayInStroke
      ..strokeCap = StrokeCap.butt;
    _line(canvas, Offset(0, y), Offset(size.width, y), paint, dashed: dashed);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.color != color || old.dashed != dashed || old.cross != cross;
}

/// The colours the sketch draws with, from the theme.
class SketchColors {
  const SketchColors({
    required this.wayIn,
    required this.exit,
    required this.node,
    required this.label,
    required this.turn,
    this.labelBackground,
  });

  final Color wayIn;
  final Color exit;
  final Color node;
  final Color label;
  final Color turn;

  /// Behind each label, so a line running under it does not strike it out.
  final Color? labelBackground;

  @override
  bool operator ==(Object other) =>
      other is SketchColors &&
      other.wayIn == wayIn &&
      other.exit == exit &&
      other.node == node &&
      other.label == label &&
      other.turn == turn &&
      other.labelBackground == labelBackground;

  @override
  int get hashCode =>
      Object.hash(wayIn, exit, node, label, turn, labelBackground);
}

/// Stroke widths of the way in and of the exit drawn over it.
const double _wayInStroke = 5;
const double _exitStroke = 2;

/// Stroke width of the glow under a passage the shared hover points at.
const double _highlightStroke = 13;

/// Dash and gap of the exit line.
const double _dash = 6;
const double _gap = 4;

void _line(
  Canvas canvas,
  Offset a,
  Offset b,
  Paint paint, {
  required bool dashed,
}) {
  if (!dashed) {
    canvas.drawLine(a, b, paint);
    return;
  }
  final length = (b - a).distance;
  if (length == 0) return;
  final dir = (b - a) / length;
  for (var d = 0.0; d < length; d += _dash + _gap) {
    final end = math.min(d + _dash, length);
    canvas.drawLine(a + dir * d, a + dir * end, paint);
  }
}

/// Paints an [OverheadSketch], scaled to fit with north up. Used on screen
/// and rendered to an image for the slate.
class OverheadSketchPainter extends CustomPainter {
  OverheadSketchPainter({
    required this.sketch,
    required this.colors,
    required this.labelStyle,
    required this.entranceLabel,
    required this.turnLabel,
    this.highlighted = const {},
    this.highlightColor,
  });

  final OverheadSketch sketch;
  final SketchColors colors;
  final TextStyle labelStyle;
  final String entranceLabel;
  final String turnLabel;

  /// Indices of the passages the shared hover points at, drawn wider in
  /// [highlightColor] under the way in.
  final Set<int> highlighted;
  final Color? highlightColor;

  /// Room kept around the drawing for node labels.
  static const double margin = 28;
  static const double _nodeRadius = 4;

  @override
  void paint(Canvas canvas, Size size) {
    if (sketch.isEmpty) return;
    final frame = sketch.fit(size.width, size.height, margin);
    Offset at(SketchPoint p) {
      final m = frame.map(p);
      return Offset(m.x, m.y);
    }

    final wayIn = Paint()
      ..color = colors.wayIn
      ..strokeWidth = _wayInStroke
      ..strokeCap = StrokeCap.round;
    final exit = Paint()
      ..color = colors.exit
      ..strokeWidth = _exitStroke;
    final highlightColor = this.highlightColor;
    if (highlightColor != null && highlighted.isNotEmpty) {
      final glow = Paint()
        ..color = highlightColor.withValues(alpha: 0.45)
        ..strokeWidth = _highlightStroke
        ..strokeCap = StrokeCap.round;
      for (final p in sketch.passages.where(
        (p) => highlighted.contains(p.index),
      )) {
        final points = p.points.map(at).toList();
        for (var i = 1; i < points.length; i++) {
          canvas.drawLine(points[i - 1], points[i], glow);
        }
      }
    }
    // Every drawn line, for the labels to keep clear of.
    final lines = <(Offset, Offset)>[];
    for (final p in sketch.passages) {
      final points = p.points.map(at).toList();
      for (var i = 1; i < points.length; i++) {
        canvas.drawLine(points[i - 1], points[i], wayIn);
        lines.add((points[i - 1], points[i]));
      }
    }
    for (final p in sketch.passages.where((p) => p.onExit)) {
      final points = p.points.map(at).toList();
      for (var i = 1; i < points.length; i++) {
        _line(canvas, points[i - 1], points[i], exit, dashed: true);
      }
    }

    final labels = <(String, Offset, Color?)>[];
    final marks = <Rect>[];
    final nodePaint = Paint()..color = colors.node;
    for (final MapEntry(key: name, value: point) in sketch.nodes.entries) {
      final o = at(point);
      if (name == overheadEntranceNode) {
        canvas.drawRect(
          Rect.fromCenter(center: o, width: 10, height: 10),
          nodePaint,
        );
        labels.add((entranceLabel, o, null));
        marks.add(Rect.fromCenter(center: o, width: 12, height: 12));
      } else if (!name.startsWith('\u0000')) {
        canvas.drawCircle(o, _nodeRadius, nodePaint);
        labels.add((name, o, null));
        marks.add(Rect.fromCircle(center: o, radius: _nodeRadius + 2));
      }
    }

    final turn = sketch.turnPoint;
    if (turn != null) {
      final o = at(turn);
      final paint = Paint()
        ..color = colors.turn
        ..strokeWidth = 2.5;
      canvas.drawLine(o + const Offset(-6, -6), o + const Offset(6, 6), paint);
      canvas.drawLine(o + const Offset(-6, 6), o + const Offset(6, -6), paint);
      labels.add((turnLabel, o, colors.turn));
      marks.add(Rect.fromCenter(center: o, width: 14, height: 14));
    }

    // Labels last, over every line, each where it covers the least.
    final placed = <Rect>[];
    for (final (text, anchor, color) in labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: labelStyle.copyWith(color: color ?? colors.label),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final rect = placeSketchLabel(
        anchor: anchor,
        size: painter.size,
        bounds: Offset.zero & size,
        lines: lines,
        avoid: [...marks, ...placed],
      );
      placed.add(rect);
      final background = colors.labelBackground;
      if (background != null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.inflate(Spacing.s2),
            const Radius.circular(Radii.r4),
          ),
          Paint()..color = background,
        );
      }
      painter
        ..paint(canvas, rect.topLeft)
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(OverheadSketchPainter old) =>
      old.sketch != sketch ||
      old.colors != colors ||
      old.labelStyle != labelStyle ||
      old.highlightColor != highlightColor ||
      !setEquals(old.highlighted, highlighted);
}
