import 'dart:ui';

/// Collision-avoiding placement for stop tags (#5292). Each tag prefers to
/// sit just right of and below its anchor (the end of its deco shelf), and
/// a plan whose tags all fit there draws them exactly so.
///
/// When stops crowd together, as a deep plan's short deep stops do, the tags
/// form a ladder in depth order: they are placed from the shallowest stop
/// down, and a tag steps straight down below every tag already placed in
/// its columns. A deeper tag therefore never sits above a shallower one it
/// shares room with, and each keeps its own stop's column, so reading down
/// the ladder follows the stops up the ascent in reverse, the same order as
/// the depth axis. A tag moved off its spot is joined to its stop by a
/// leader ([needsLeader]). A ladder that reaches the bottom of the plot
/// carries on along it, beside its last tag.
///
/// The order holds while the ladder and that row have room. When both run
/// out, as on a short chart crowded with stops, a tag takes the free spot
/// nearest its home anywhere in the plot, above it if need be. Only a plot
/// with no free spot left at all has a tag clamped where it covers another.
///
/// Deterministic and O(n^2), which is fine for the tag counts a dive plan
/// produces.
class StopTagLayouter {
  /// How far right of and below its anchor a tag sits when it has room.
  static const offset = Offset(6, 4);

  static List<Rect> layout({
    required List<Offset> anchors,
    required List<Size> sizes,
    required Rect bounds,
    double gap = 2,
  }) {
    assert(anchors.length == sizes.length);

    // Shallowest on the chart first; a plan lists its stops deepest first,
    // so between stops at one depth the later one goes first. The tie is
    // broken here: List.sort is not stable for longer lists.
    final order = [for (var i = 0; i < anchors.length; i++) i]
      ..sort((a, b) {
        final byDepth = anchors[a].dy.compareTo(anchors[b].dy);
        return byDepth != 0 ? byDepth : b.compareTo(a);
      });
    final placed = List<Rect?>.filled(anchors.length, null);
    for (final i in order) {
      final others = placed.whereType<Rect>().toList();
      final home = naturalRect(
        anchor: anchors[i],
        size: sizes[i],
        bounds: bounds,
      );
      var candidate = home;
      var guard = 0;
      while (guard++ < anchors.length + 2) {
        // Every tag already placed in this tag's columns is shallower, so
        // this one goes below all of them: below only the ones it would
        // cover could slot it into a gap above a shallower tag.
        final above = [
          for (final p in others)
            if (_sharesColumns(candidate, p, gap)) p,
        ];
        if (above.isEmpty) break;
        final top = _max(above.map((r) => r.bottom)) + gap;
        if (top <= candidate.top) break;
        if (top + candidate.height <= bounds.bottom) {
          candidate = Rect.fromLTWH(
            candidate.left,
            top,
            candidate.width,
            candidate.height,
          );
          break;
        }
        // No room left below: carry on along the bottom of the plot, beside
        // the end of the ladder, so the deepest tags stay next to it.
        final beside = _max(above.map((r) => r.right)) + gap;
        if (beside + candidate.width > bounds.right) {
          candidate = _freeSpot(home, others, bounds, gap) ?? candidate;
          break;
        }
        candidate = Rect.fromLTWH(
          beside,
          bounds.bottom - candidate.height,
          candidate.width,
          candidate.height,
        );
      }
      placed[i] = _clamp(candidate, bounds);
    }
    return [for (final r in placed) r!];
  }

  /// Where a tag sits when nothing crowds it: [offset] from its [anchor],
  /// pulled inside [bounds].
  static Rect naturalRect({
    required Offset anchor,
    required Size size,
    required Rect bounds,
  }) => _clamp(
    Rect.fromLTWH(
      anchor.dx + offset.dx,
      anchor.dy + offset.dy,
      size.width,
      size.height,
    ),
    bounds,
  );

  /// Whether the tag laid out at [rect] was moved off its natural spot, so
  /// the chart draws a leader from its [anchor] to it.
  static bool needsLeader({
    required Offset anchor,
    required Rect rect,
    required Rect bounds,
  }) {
    final home = naturalRect(anchor: anchor, size: rect.size, bounds: bounds);
    return (home.topLeft - rect.topLeft).distance > 0.5;
  }

  /// The point on [rect] nearest its [anchor], where a leader meets the tag.
  static Offset leaderEnd({required Offset anchor, required Rect rect}) =>
      Offset(
        anchor.dx.clamp(rect.left, rect.right),
        anchor.dy.clamp(rect.top, rect.bottom),
      );

  static Rect _clamp(Rect r, Rect bounds) {
    var dx = 0.0;
    if (r.right > bounds.right) dx = bounds.right - r.right;
    if (r.left + dx < bounds.left) dx = bounds.left - r.left;
    var dy = 0.0;
    if (r.bottom > bounds.bottom) dy = bounds.bottom - r.bottom;
    if (r.top + dy < bounds.top) dy = bounds.top - r.top;
    return r.translate(dx, dy);
  }

  /// The free spot nearest [home] that covers no tag in [placed], searched
  /// over the whole plot on a grid of half a tag: the last resort when the
  /// ladder and the row along the bottom have no room left. Null when the
  /// plot has no free spot at all.
  static Rect? _freeSpot(
    Rect home,
    List<Rect> placed,
    Rect bounds,
    double gap,
  ) {
    final stepX = home.width / 2;
    final stepY = home.height / 2;
    if (stepX <= 0 || stepY <= 0) return null;
    Rect? best;
    var bestDistance = double.infinity;
    for (
      var top = bounds.top;
      top + home.height <= bounds.bottom;
      top += stepY
    ) {
      for (
        var left = bounds.left;
        left + home.width <= bounds.right;
        left += stepX
      ) {
        final r = Rect.fromLTWH(left, top, home.width, home.height);
        final distance = (r.topLeft - home.topLeft).distanceSquared;
        if (distance >= bestDistance) continue;
        if (placed.any((p) => _collides(r, p, gap))) continue;
        best = r;
        bestDistance = distance;
      }
    }
    return best;
  }

  static bool _collides(Rect rect, Rect other, double gap) =>
      other.inflate(gap / 2).overlaps(rect.inflate(gap / 2));

  static double _max(Iterable<double> values) =>
      values.reduce((a, b) => a > b ? a : b);

  /// Whether [rect] and [other], kept [gap] apart, would share any column.
  static bool _sharesColumns(Rect rect, Rect other, double gap) =>
      rect.left < other.right + gap && other.left < rect.right + gap;
}
