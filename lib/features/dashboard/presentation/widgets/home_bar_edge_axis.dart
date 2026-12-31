import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';

/// One label [homeBarEdgeLabels] places: the bar edge it names, its text,
/// and where its left side sits along the axis.
typedef HomeBarEdgeLabel = ({int edge, String text, double left});

/// Where to draw [labels], one per bar edge (one more than there are bars),
/// along an axis [width] wide, the bars evenly spaced across it.
///
/// Each label is centred on its edge, pulled in at the two ends so it stays
/// inside the axis. Where every label does not fit with [minGap] between
/// neighbours, only every second edge is labelled, then every third, and so
/// on: the smallest step from the first edge that fits (issue #5817). The
/// last label drawn carries [unit]. An empty label (the far edge of an
/// open-ended band) is never drawn. Where not even two labels fit, the
/// first edge's is drawn alone.
List<HomeBarEdgeLabel> homeBarEdgeLabels({
  required List<String> labels,
  required double width,
  required double Function(String text) measure,
  String unit = '',
  double minGap = Spacing.s4,
}) {
  if (labels.length < 2 || width <= 0 || !width.isFinite) return const [];
  final slot = width / (labels.length - 1);
  List<HomeBarEdgeLabel> place(int step) {
    final edges = [
      for (var e = 0; e < labels.length; e += step)
        if (labels[e].isNotEmpty) e,
    ];
    return [
      for (final (i, e) in edges.indexed)
        _placed(
          e,
          i == edges.length - 1 ? '${labels[e]}$unit' : labels[e],
          slot,
          width,
          measure,
        ),
    ];
  }

  bool fits(List<HomeBarEdgeLabel> placed) {
    for (var i = 1; i < placed.length; i++) {
      final before = placed[i - 1];
      final right = before.left + measure(before.text);
      if (placed[i].left - right < minGap) return false;
    }
    return true;
  }

  for (var step = 1; step < labels.length; step++) {
    final placed = place(step);
    if (placed.length > 1 && fits(placed)) return placed;
  }
  // Not even two fit: the first edge alone, with the unit.
  final first = labels.indexWhere((l) => l.isNotEmpty);
  if (first < 0) return const [];
  return [_placed(first, '${labels[first]}$unit', slot, width, measure)];
}

/// The style a [Text] with [style] draws in under [context], for measuring
/// it beforehand: the inherited default text style with [style] over it, and
/// bold where the system's Bold Text setting is on, as [Text] itself applies
/// it. Measured without that, a label drawn bold is wider than measured.
TextStyle homeChartMeasureStyle(BuildContext context, TextStyle? style) {
  final merged = DefaultTextStyle.of(context).style.merge(style);
  return MediaQuery.boldTextOf(context)
      ? merged.merge(const TextStyle(fontWeight: FontWeight.bold))
      : merged;
}

HomeBarEdgeLabel _placed(
  int edge,
  String text,
  double slot,
  double width,
  double Function(String text) measure,
) {
  final w = measure(text);
  final centred = edge * slot - w / 2;
  final left = w >= width ? 0.0 : centred.clamp(0.0, width - w);
  return (edge: edge, text: text, left: left);
}

/// A row of labels under a row of bars, each naming the edge between two
/// bars rather than the bar itself (issue #5817): a band's edge ("40") is
/// shorter than its range ("40-50m"), so a deep log's many narrow bars still
/// get whole labels, thinned to every second or third edge where even those
/// would collide. A short tick marks every edge, labelled or not.
class HomeBarEdgeAxis extends StatelessWidget {
  /// One per bar edge, shallow to deep: one more than there are bars. An
  /// empty one is never drawn.
  final List<String> labels;

  /// Appended to the last label drawn ("m", "ft").
  final String unit;

  final TextStyle? style;

  const HomeBarEdgeAxis({
    required this.labels,
    this.unit = '',
    this.style,
    super.key,
  });

  /// How far each edge's tick reaches down from the bars: off the spacing
  /// scale because it is a mark, not a gap, and 3 is long enough to read as
  /// a tick at the panels' 9 point labels without pushing them away from
  /// the bars they name.
  static const double _tick = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = homeChartMeasureStyle(context, style);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        );
        final List<HomeBarEdgeLabel> placed;
        final double lineHeight;
        try {
          double measure(String text) {
            painter
              ..text = TextSpan(text: text, style: textStyle)
              ..layout();
            return painter.width;
          }

          placed = homeBarEdgeLabels(
            labels: labels,
            width: box.maxWidth,
            measure: measure,
            unit: unit,
          );
          measure('0');
          lineHeight = painter.height;
        } finally {
          painter.dispose();
        }
        return SizedBox(
          height: _tick + lineHeight,
          child: Stack(
            clipBehavior: Clip.none,
            textDirection: TextDirection.ltr,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _EdgeTicksPainter(
                    edges: labels.length,
                    height: _tick,
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
              ),
              // The panel's own label reads every band with its count; the
              // bare edge numbers would only repeat it in pieces.
              for (final p in placed)
                Positioned(
                  left: p.left,
                  top: _tick,
                  child: ExcludeSemantics(
                    child: Text(
                      p.text,
                      maxLines: 1,
                      softWrap: false,
                      textAlign: TextAlign.left,
                      textDirection: TextDirection.ltr,
                      style: style,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EdgeTicksPainter extends CustomPainter {
  final int edges;
  final double height;
  final Color color;

  _EdgeTicksPainter({
    required this.edges,
    required this.height,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (edges < 2 || size.width <= 0) return;
    final slot = size.width / (edges - 1);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var e = 0; e < edges; e++) {
      // Inset half a pixel at the ends so the outer ticks are not cut.
      final x = (e * slot).clamp(0.5, size.width - 0.5);
      canvas.drawLine(Offset(x, 0), Offset(x, height), paint);
    }
  }

  @override
  bool shouldRepaint(_EdgeTicksPainter old) =>
      old.edges != edges || old.height != height || old.color != color;
}
