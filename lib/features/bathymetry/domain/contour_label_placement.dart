import 'dart:math' as math;
import 'dart:ui';

/// A depth label placed along a contour line, in screen pixels.
class PlacedLabel {
  /// Where the label's centre sits.
  final Offset center;

  /// The line's direction under the label, in radians, kept within
  /// (-pi/2, pi/2] so text never reads upside down.
  final double angle;

  final String text;

  const PlacedLabel({
    required this.center,
    required this.angle,
    required this.text,
  });
}

/// How far apart labels sit along one line, in pixels of path length.
const double kContourLabelSpacing = 280;

/// Space kept clear around a label, so neighbours never touch.
const double _labelMargin = 4;

/// The chord across a label's stretch must be nearly as long as the stretch
/// itself, or the line bends too much under the text to read along it.
const double _minStraightness = 0.9;

/// Places depth labels along screen-space contour [lines] (issue #5356).
///
/// Each line is offered a label every [spacing] px of its length, starting
/// [spacing] / 2 in. A spot is kept only where the line runs nearly straight
/// for the label's whole width, where the label fits inside [viewport], and
/// where it overlaps no label already kept. Major lines are placed first,
/// so where space is short the major depths are the ones written.
List<PlacedLabel> placeContourLabels({
  required List<({List<Offset> points, String text, bool isMajor})> lines,
  required Size Function(String text) measure,
  required Size viewport,
  double spacing = kContourLabelSpacing,
}) {
  final ordered = [
    ...lines.where((l) => l.isMajor),
    ...lines.where((l) => !l.isMajor),
  ];
  final screen = Offset.zero & viewport;
  final placed = <PlacedLabel>[];
  final taken = <Rect>[];

  for (final line in ordered) {
    final path = _Polyline(line.points);
    if (path.length <= 0) continue;
    final size = measure(line.text);
    for (var at = spacing / 2; at < path.length; at += spacing) {
      final start = at - size.width / 2;
      final end = at + size.width / 2;
      if (start < 0 || end > path.length) continue;

      final a = path.pointAt(start);
      final b = path.pointAt(end);
      final chord = b - a;
      if (chord.distance < size.width * _minStraightness) continue;
      if (!path.staysNear(start, end, a, b, size.height / 2)) continue;

      var angle = math.atan2(chord.dy, chord.dx);
      if (angle > math.pi / 2) angle -= math.pi;
      if (angle <= -math.pi / 2) angle += math.pi;

      final center = path.pointAt(at);
      final box = _boxOf(center, size, angle).inflate(_labelMargin);
      if (!_contains(screen, box)) continue;
      if (taken.any(box.overlaps)) continue;

      taken.add(box);
      placed.add(PlacedLabel(center: center, angle: angle, text: line.text));
    }
  }
  return placed;
}

/// The axis-aligned box around a [size] label turned by [angle].
Rect _boxOf(Offset center, Size size, double angle) {
  final c = math.cos(angle).abs();
  final s = math.sin(angle).abs();
  return Rect.fromCenter(
    center: center,
    width: size.width * c + size.height * s,
    height: size.width * s + size.height * c,
  );
}

bool _contains(Rect outer, Rect inner) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

/// A polyline measured by path length.
class _Polyline {
  _Polyline(this.points) : _cumulative = _cumulativeOf(points);

  final List<Offset> points;
  final List<double> _cumulative;

  double get length => _cumulative.isEmpty ? 0 : _cumulative.last;

  static List<double> _cumulativeOf(List<Offset> points) {
    if (points.length < 2) return const [];
    final out = <double>[0];
    for (var i = 1; i < points.length; i++) {
      out.add(out.last + (points[i] - points[i - 1]).distance);
    }
    return out;
  }

  /// The point [distance] px along the line.
  Offset pointAt(double distance) {
    for (var i = 1; i < _cumulative.length; i++) {
      if (distance <= _cumulative[i]) {
        final segment = _cumulative[i] - _cumulative[i - 1];
        final t = segment == 0
            ? 0.0
            : (distance - _cumulative[i - 1]) / segment;
        return Offset.lerp(points[i - 1], points[i], t)!;
      }
    }
    return points.last;
  }

  /// Whether every vertex between [from] and [to] px along the line lies
  /// within [tolerance] px of the chord from [a] to [b].
  bool staysNear(double from, double to, Offset a, Offset b, double tolerance) {
    final chord = b - a;
    final length = chord.distance;
    for (var i = 0; i < points.length; i++) {
      final d = _cumulative[i];
      if (d <= from || d >= to) continue;
      final v = points[i] - a;
      final off = (v.dx * chord.dy - v.dy * chord.dx).abs() / length;
      if (off > tolerance) return false;
    }
    return true;
  }
}
