/// What a video export draws over its frames (issue #5143): small images
/// (sprites) the app has drawn, and where each sits through the clip.
///
/// Every rect is in pixels of the output frame as it is DISPLAYED (upright,
/// after any rotation the clip carries, at the output size). An encoder
/// whose frames are stored turned maps them into the stored orientation.
library;

import 'dart:math' as math;

/// A rectangle in output display pixels.
class OverlayRect {
  const OverlayRect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  /// The rect [t] of the way from this one to [to] (0 is this, 1 is [to]).
  OverlayRect lerp(OverlayRect to, double t) => OverlayRect(
    left + (to.left - left) * t,
    top + (to.top - top) * t,
    width + (to.width - width) * t,
    height + (to.height - height) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is OverlayRect &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'OverlayRect($left, $top, $width, $height)';
}

/// Where a placement's sprite is at [timeMs] into the clip.
class OverlayKeyframe {
  const OverlayKeyframe(this.timeMs, this.rect);

  final int timeMs;
  final OverlayRect rect;
}

/// An image the app drew, at its final pixel size: a PNG with alpha at
/// [path], [width] by [height] pixels.
class OverlaySprite {
  const OverlaySprite({
    required this.id,
    required this.path,
    required this.width,
    required this.height,
  });

  final int id;
  final String path;
  final int width;
  final int height;
}

/// One sprite drawn from [startMs] up to [endMs] of the clip, at a rect
/// that moves linearly between its [keys].
class OverlayPlacement {
  OverlayPlacement({
    required this.spriteId,
    required this.startMs,
    required this.endMs,
    required List<OverlayKeyframe> keys,
  }) : assert(keys.isNotEmpty, 'a placement has at least one key'),
       keys = List.unmodifiable(
         List.of(keys)..sort((a, b) => a.timeMs.compareTo(b.timeMs)),
       );

  final int spriteId;
  final int startMs;
  final int endMs;

  /// Sorted by time.
  final List<OverlayKeyframe> keys;

  bool activeAt(double ms) => ms >= startMs && ms < endMs;

  /// The rect at [ms]: the blend of the keys around it, the first key's
  /// before it and the last key's after it.
  OverlayRect rectAt(double ms) {
    if (ms <= keys.first.timeMs) return keys.first.rect;
    if (ms >= keys.last.timeMs) return keys.last.rect;
    var low = 1, high = keys.length - 1;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (keys[mid].timeMs < ms) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final lo = keys[low - 1], hi = keys[low];
    return lo.rect.lerp(hi.rect, (ms - lo.timeMs) / (hi.timeMs - lo.timeMs));
  }
}

/// Every sprite an export draws and every placement of one. Placements
/// draw in list order, later ones on top.
class OverlayTimeline {
  OverlayTimeline({
    required List<OverlaySprite> sprites,
    required this.placements,
  }) : sprites = List.unmodifiable(sprites);

  final List<OverlaySprite> sprites;
  final List<OverlayPlacement> placements;

  bool get isEmpty => placements.isEmpty;

  /// The timeline as the native encoders receive it.
  Map<String, Object> toChannel() => {
    'sprites': [
      for (final s in sprites)
        {'id': s.id, 'path': s.path, 'w': s.width, 'h': s.height},
    ],
    'placements': [
      for (final p in placements)
        {
          's': p.spriteId,
          'a': p.startMs,
          'b': p.endMs,
          'k': [
            for (final k in p.keys)
              [k.timeMs, k.rect.left, k.rect.top, k.rect.width, k.rect.height],
          ],
        },
    ],
  };
}

/// The display size an encode writes for a [width] by [height] source when
/// asked for [shortSide] (issue #5143): the short side brought down to it,
/// the aspect kept, both sides even. A source already at or under it, or
/// no [shortSide], keeps its size: an export is never upscaled. Each native
/// encoder works this out the same way.
({int width, int height}) scaledOutputSize({
  required int width,
  required int height,
  int? shortSide,
}) {
  final short = math.min(width, height);
  if (shortSide == null || short <= shortSide) {
    return (width: width, height: height);
  }
  final scale = shortSide / short;
  int even(double v) => (v / 2).round() * 2;
  return width <= height
      ? (width: shortSide, height: even(height * scale))
      : (width: even(width * scale), height: shortSide);
}
