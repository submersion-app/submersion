import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:submersion_transcoder/src/overlay_timeline.dart';

/// The part of the displayed frame an overlay ever covers, in whole output
/// pixels. Every side is even, as 4:2:0 video needs.
typedef OverlayArea = ({int left, int top, int width, int height});

/// The area of a [width] by [height] frame that [overlay] ever draws in, or
/// null when it draws nothing there. A placement moves in straight lines
/// between its keys, so the keys bound it.
OverlayArea? overlayAreaOf(
  OverlayTimeline overlay, {
  required int width,
  required int height,
}) {
  var left = double.infinity, top = double.infinity;
  var right = double.negativeInfinity, bottom = double.negativeInfinity;
  for (final placement in overlay.placements) {
    if (placement.endMs <= placement.startMs) continue;
    for (final key in placement.keys) {
      final r = key.rect;
      if (r.width <= 0 || r.height <= 0) continue;
      left = math.min(left, r.left);
      top = math.min(top, r.top);
      right = math.max(right, r.left + r.width);
      bottom = math.max(bottom, r.top + r.height);
    }
  }
  if (!left.isFinite) return null;
  int down(double v, int max) => (v.clamp(0, max) / 2).floor() * 2;
  int up(double v, int max) => math.min((v.clamp(0, max) / 2).ceil() * 2, max);
  final x = down(left, width), y = down(top, height);
  final w = (up(right, width) - x) ~/ 2 * 2;
  final h = (up(bottom, height) - y) ~/ 2 * 2;
  return w <= 0 || h <= 0 ? null : (left: x, top: y, width: w, height: h);
}

/// [overlay], laid out on a frame shown at [from], for one of [to]: a clip
/// whose pixels are not square is stored narrower or wider than it is shown.
/// Left as it is when the two differ only by what makes a side even.
OverlayTimeline overlayFittedTo(
  OverlayTimeline overlay,
  ({int width, int height}) from,
  ({int width, int height}) to,
) {
  if ((from.width - to.width).abs() <= 2 &&
      (from.height - to.height).abs() <= 2) {
    return overlay;
  }
  final across = to.width / from.width, down = to.height / from.height;
  OverlayRect fit(OverlayRect r) => OverlayRect(
    r.left * across,
    r.top * down,
    r.width * across,
    r.height * down,
  );
  return OverlayTimeline(
    sprites: overlay.sprites,
    placements: [
      for (final p in overlay.placements)
        OverlayPlacement(
          spriteId: p.spriteId,
          startMs: p.startMs,
          endMs: p.endMs,
          keys: [
            for (final k in p.keys) OverlayKeyframe(k.timeMs, fit(k.rect)),
          ],
        ),
    ],
  );
}

/// Whether anything in [overlay] moves or changes size while it is shown.
bool overlayMoves(OverlayTimeline overlay) => overlay.placements.any(
  (p) => p.keys.any((key) => key.rect != p.keys.first.rect),
);

/// The overlay of a video export (issue #5143) as pictures of [area], for
/// the Linux encoder (issue #3606) to hand ffmpeg. Sprites are read when
/// first drawn and let go once nothing shown uses them, so a long clip's
/// are never all in memory.
class LinuxOverlayCanvas {
  LinuxOverlayCanvas(this.overlay, this.area)
    : _pixels = Uint8List(area.width * area.height * 4),
      _sprites = {for (final s in overlay.sprites) s.id: s};

  final OverlayTimeline overlay;
  final OverlayArea area;
  final Uint8List _pixels;
  final Map<int, OverlaySprite> _sprites;
  final _loaded = <int, _Sprite>{};
  var _drawn = const <(int, OverlayRect)>[];

  /// Draws what is shown at [ms]. Returns whether that differs from what
  /// [pixels] last held.
  bool drawAt(double ms) {
    final shown = [
      for (final p in overlay.placements)
        if (p.activeAt(ms)) (p.spriteId, p.rectAt(ms)),
    ];
    if (_same(shown, _drawn)) return false;
    for (final (_, rect) in _drawn) {
      _clear(rect);
    }
    _drawn = shown;
    _loaded.removeWhere((id, _) => !shown.any((s) => s.$1 == id));
    for (final (id, rect) in shown) {
      final sprite = _sprites[id];
      if (sprite == null) continue;
      _draw(_loaded[id] ??= _Sprite.read(sprite.path), rect);
    }
    return true;
  }

  /// RGBA rows of [area], the colours not multiplied by alpha. Reused by
  /// the next [drawAt].
  Uint8List get pixels => _pixels;

  static bool _same(List<(int, OverlayRect)> a, List<(int, OverlayRect)> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The canvas pixels [rect] touches.
  ({int x0, int y0, int x1, int y1}) _touched(OverlayRect rect) => (
    x0: math.max(0, (rect.left - area.left).floor()),
    y0: math.max(0, (rect.top - area.top).floor()),
    x1: math.min(area.width, (rect.left + rect.width - area.left).ceil()),
    y1: math.min(area.height, (rect.top + rect.height - area.top).ceil()),
  );

  void _clear(OverlayRect rect) {
    final t = _touched(rect);
    if (t.x1 <= t.x0) return;
    for (var y = t.y0; y < t.y1; y++) {
      final row = y * area.width;
      _pixels.fillRange((row + t.x0) * 4, (row + t.x1) * 4, 0);
    }
  }

  /// [sprite] stretched over [rect], over what is there: bilinear with the
  /// edges held, as the Windows encoder draws it.
  void _draw(_Sprite sprite, OverlayRect rect) {
    if (rect.width <= 0 || rect.height <= 0) return;
    final t = _touched(rect);
    final across = sprite.width / rect.width;
    final down = sprite.height / rect.height;
    final src = sprite.premultiplied;
    for (var y = t.y0; y < t.y1; y++) {
      final v = (area.top + y + 0.5 - rect.top) * down - 0.5;
      if (v < -0.5 || v > sprite.height - 0.5) continue;
      final v0 = v.floor().clamp(0, sprite.height - 1);
      final v1 = math.min(v0 + 1, sprite.height - 1);
      final fv = (v - v0).clamp(0.0, 1.0);
      for (var x = t.x0; x < t.x1; x++) {
        final u = (area.left + x + 0.5 - rect.left) * across - 0.5;
        if (u < -0.5 || u > sprite.width - 0.5) continue;
        final u0 = u.floor().clamp(0, sprite.width - 1);
        final u1 = math.min(u0 + 1, sprite.width - 1);
        final fu = (u - u0).clamp(0.0, 1.0);
        final a = (v0 * sprite.width + u0) * 4;
        final b = (v0 * sprite.width + u1) * 4;
        final c = (v1 * sprite.width + u0) * 4;
        final d = (v1 * sprite.width + u1) * 4;
        double at(int ch) =>
            (src[a + ch] * (1 - fu) + src[b + ch] * fu) * (1 - fv) +
            (src[c + ch] * (1 - fu) + src[d + ch] * fu) * fv;
        final alpha = at(3);
        if (alpha <= 0) continue;
        final to = (y * area.width + x) * 4;
        final under = _pixels[to + 3] * (1 - alpha / 255);
        final over = alpha + under;
        for (var ch = 0; ch < 3; ch++) {
          final colour = (at(ch) * 255 + _pixels[to + ch] * under) / over;
          _pixels[to + ch] = colour.round().clamp(0, 255);
        }
        _pixels[to + 3] = over.round().clamp(0, 255);
      }
    }
  }
}

class _Sprite {
  _Sprite(this.width, this.height, this.premultiplied);

  /// Throws a [FormatException] when [path] is not a picture.
  factory _Sprite.read(String path) {
    final decoded = img.decodePng(File(path).readAsBytesSync());
    if (decoded == null) throw FormatException('not a PNG: $path');
    final out = Float32List(decoded.width * decoded.height * 4);
    var i = 0;
    for (final pixel in decoded) {
      // Normalised: a picture may hold 16 bits, or no alpha, which is 1.
      final alpha = pixel.aNormalized;
      out[i] = pixel.rNormalized * alpha * 255;
      out[i + 1] = pixel.gNormalized * alpha * 255;
      out[i + 2] = pixel.bNormalized * alpha * 255;
      out[i + 3] = alpha * 255.0;
      i += 4;
    }
    return _Sprite(decoded.width, decoded.height, out);
  }

  final int width;
  final int height;

  /// RGBA, the colours multiplied by alpha.
  final Float32List premultiplied;
}
