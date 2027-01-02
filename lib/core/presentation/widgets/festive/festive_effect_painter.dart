import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/festive/festive_motif.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_glyphs.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_swim.dart';

/// Draws [motif] as one still mark centred on the origin, for an icon.
void paintFestiveMark(Canvas canvas, FestiveMotif motif, double r) {
  switch (motif) {
    case FestiveMotif.newYear:
      FestiveGlyphs.firework(canvas, r, 1, FestiveGlyphs.gold, 0.4);
    case FestiveMotif.christmas:
      FestiveGlyphs.snowflake(canvas, r, 1);
    case FestiveMotif.orthodoxChristmas:
      FestiveGlyphs.star(canvas, r, 1, points: 8);
    case FestiveMotif.easter:
      FestiveGlyphs.egg(
        canvas,
        r,
        1,
        const Color(0xFFFFF176),
        const Color(0xFFEF6C00),
      );
    case FestiveMotif.orthodoxEaster:
      FestiveGlyphs.egg(
        canvas,
        r,
        1,
        const Color(0xFFC62828),
        FestiveGlyphs.gold,
      );
    case FestiveMotif.eidAlFitr:
      FestiveGlyphs.fanous(canvas, r, 1);
    case FestiveMotif.eidAlAdha:
      FestiveGlyphs.crescent(canvas, r, 1);
    case FestiveMotif.lunarNewYear:
      FestiveGlyphs.paperLantern(canvas, r, 1, FestiveGlyphs.red);
    case FestiveMotif.midAutumn:
      FestiveGlyphs.fullMoon(canvas, r * 0.8, 1);
    case FestiveMotif.diwali:
      FestiveGlyphs.diya(canvas, r, 1, 1);
    case FestiveMotif.hanukkah:
      FestiveGlyphs.nineCandles(canvas, r, 1, 1);
    case FestiveMotif.oceanDay:
      FestiveGlyphs.turtle(canvas, r, 1, 0);
    case FestiveMotif.marineDay:
      FestiveGlyphs.fish(canvas, r, 1, Colors.white);
  }
}

typedef _Spot = ({double x, double scale, double speed, double phase});

/// Places across the width, ordered so that a narrow banner can take only
/// the first few and still look evenly filled.
const List<_Spot> _spots = [
  (x: 0.50, scale: 1.00, speed: 0.50, phase: 0.45),
  (x: 0.86, scale: 0.90, speed: 0.60, phase: 0.70),
  (x: 0.14, scale: 0.90, speed: 0.55, phase: 0.30),
  (x: 0.68, scale: 0.75, speed: 0.70, phase: 0.22),
  (x: 0.32, scale: 0.80, speed: 0.65, phase: 0.62),
  (x: 0.95, scale: 0.65, speed: 0.80, phase: 0.38),
  (x: 0.05, scale: 0.65, speed: 0.75, phase: 0.66),
  (x: 0.77, scale: 0.60, speed: 0.85, phase: 0.55),
  (x: 0.41, scale: 0.60, speed: 0.80, phase: 0.25),
  (x: 0.59, scale: 0.60, speed: 0.90, phase: 0.74),
  (x: 0.23, scale: 0.60, speed: 0.85, phase: 0.50),
];

/// Paints a festival's motif in place of the ocean bubbles.
class FestiveEffectPainter extends CustomPainter {
  const FestiveEffectPainter({
    required this.motif,
    required this.animationValue,
    required this.opacity,
    this.textSide,
  });

  final FestiveMotif motif;

  /// Position in animation cycles, as the ocean painter counts them.
  final double animationValue;
  final double opacity;

  /// The direction of the text the drawings pass behind, which starts at the
  /// leading edge as in the home banner. The drawings are held back there so
  /// it stays easy to read. Null for a screen with its content in the middle,
  /// where they are held back instead.
  final TextDirection? textSide;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final r = (size.height * 0.24).clamp(12.0, 40.0);
    switch (motif) {
      case FestiveMotif.newYear:
        _burst(canvas, size, r * 2);
      case FestiveMotif.christmas:
        _drift(canvas, size, r * 0.75, down: true, (i, s, a) {
          FestiveGlyphs.snowflake(canvas, s, a);
        });
      case FestiveMotif.orthodoxChristmas:
        _drift(canvas, size, r * 0.75, down: true, (i, s, a) {
          i.isEven
              ? FestiveGlyphs.star(canvas, s, a, points: 8)
              : FestiveGlyphs.snowflake(canvas, s, a);
        });
      case FestiveMotif.easter:
        const dyes = [
          (Color(0xFFF48FB1), Color(0xFFFFFFFF)),
          (Color(0xFFFFF176), Color(0xFFEF6C00)),
          (Color(0xFFCE93D8), Color(0xFFFFF59D)),
          (Color(0xFFAED581), Color(0xFFFFFFFF)),
        ];
        _drift(canvas, size, r * 0.85, (i, s, a) {
          final (base, band) = dyes[i % dyes.length];
          FestiveGlyphs.egg(canvas, s, a, base, band);
        });
      case FestiveMotif.orthodoxEaster:
        _drift(canvas, size, r * 0.85, (i, s, a) {
          FestiveGlyphs.egg(
            canvas,
            s,
            a,
            const Color(0xFFC62828),
            FestiveGlyphs.gold,
          );
        });
      case FestiveMotif.eidAlFitr:
        _hang(canvas, size, r, (i, s, a) {
          i % 3 == 1
              ? FestiveGlyphs.crescent(canvas, s * 0.8, a)
              : FestiveGlyphs.fanous(canvas, s, a);
        });
      case FestiveMotif.eidAlAdha:
        _hang(canvas, size, r * 0.8, (i, s, a) {
          i % 3 == 0
              ? FestiveGlyphs.crescent(canvas, s, a)
              : FestiveGlyphs.star(canvas, s * 0.6, a);
        });
      case FestiveMotif.lunarNewYear:
        _hang(canvas, size, r, (i, s, a) {
          FestiveGlyphs.paperLantern(canvas, s, a, FestiveGlyphs.red);
        });
      case FestiveMotif.midAutumn:
        canvas.save();
        // Above the content where that is in the middle.
        final moonHeight = textSide == null ? 0.14 : 0.5;
        canvas.translate(_place(0.72, size), size.height * moonHeight);
        FestiveGlyphs.fullMoon(
          canvas,
          r * 1.2,
          _alphaAt(_place(0.72, size), size),
        );
        canvas.restore();
        _drift(canvas, size, r * 0.75, skip: 3, (i, s, a) {
          FestiveGlyphs.paperLantern(canvas, s, a, const Color(0xFFFF8F00));
        });
      case FestiveMotif.diwali:
        _stand(canvas, size, r * 0.85, (i, s, a, flicker) {
          FestiveGlyphs.diya(canvas, s, a, flicker);
        });
      case FestiveMotif.hanukkah:
        _stand(canvas, size, r * 1.35, every: 2.6, (i, s, a, flicker) {
          FestiveGlyphs.nineCandles(canvas, s, a, flicker);
        });
      case FestiveMotif.oceanDay:
        _swim(canvas, size, r * 0.7, isSlow: _isTurtle, (i, s, a) {
          _isTurtle(i)
              ? FestiveGlyphs.turtle(
                  canvas,
                  s * 1.7,
                  a,
                  math.sin(animationValue * 8 * math.pi),
                )
              : FestiveGlyphs.fish(canvas, s, a, _fishColor(i));
        });
      case FestiveMotif.marineDay:
        _waves(canvas, size, r * 0.8);
        _swim(canvas, size, r * 0.6, (i, s, a) {
          FestiveGlyphs.fish(canvas, s, a, _fishColor(i));
        });
    }
  }

  static bool _isTurtle(int i) => i % 5 == 0;

  static bool _isJellyfish(int i) => i == 2 || i == 6;

  static Color _fishColor(int i) =>
      const [Color(0xFFFFCC80), Color(0xFFFFF176), Color(0xFFFFFFFF)][i % 3];

  /// A drawing's place across [size] for [share] of the way from the leading
  /// edge.
  double _place(double share, Size size) =>
      size.width * (textSide == TextDirection.rtl ? 1 - share : share);

  double _alphaAt(double x, Size size) {
    const heldBack = 0.35;
    final side = textSide;
    if (side == null) {
      // Clear of the lock screen's form and the splash's progress.
      final fromMiddle = (x - size.width / 2).abs();
      final t = ((fromMiddle - 240) / 60).clamp(0.0, 1.0);
      return opacity * (heldBack + (1 - heldBack) * t);
    }
    final share = side == TextDirection.rtl
        ? 1 - x / size.width
        : x / size.width;
    // How far the greeting and the numbers beside or below it reach. In a
    // window between a phone and a full desktop they fill the banner.
    final textEnd = switch (size.width) {
      < 600 => 0.72,
      < 1200 => 1.0,
      _ => 0.8,
    };
    final t = ((share - textEnd) / 0.08).clamp(0.0, 1.0);
    return opacity * (heldBack + (1 - heldBack) * t);
  }

  /// Fewer drawings on a phone than across a desktop banner.
  int _count(Size size) => (size.width / 90).round().clamp(5, _spots.length);

  void _at(Canvas canvas, double x, double y, double angle, VoidCallback draw) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(angle);
    draw();
    canvas.restore();
  }

  void _drift(
    Canvas canvas,
    Size size,
    double r,
    void Function(int i, double r, double a) draw, {
    bool down = false,
    int? skip,
  }) {
    for (var i = 0; i < _count(size); i++) {
      if (i == skip) continue;
      final spot = _spots[i];
      final progress = (animationValue * spot.speed + spot.phase) % 1.0;
      final travel = (size.height + r * 2.4) * progress - r * 1.2;
      final sway = math.sin(progress * 4 * math.pi);
      _at(
        canvas,
        _place(spot.x, size) + sway * 4,
        down ? travel : size.height - travel,
        down ? progress * math.pi : sway * 0.15,
        () => draw(i, r * spot.scale, _alphaAt(_place(spot.x, size), size)),
      );
    }
  }

  /// Rockets that climb from the bottom edge, slow down and go off.
  void _burst(Canvas canvas, Size size, double r) {
    const colors = [
      FestiveGlyphs.gold,
      Color(0xFFFF5252),
      Color(0xFF69F0AE),
      Color(0xFF40C4FF),
      Color(0xFFEA80FC),
    ];
    for (var i = 0; i < _count(size); i++) {
      final spot = _spots[i];
      final cycle = animationValue * (0.8 + spot.speed) * 1.6 + spot.phase * 3;
      final part = cycle % 1.0;
      // Never twice in the same place or colour.
      final round = cycle.floor();
      final odd = ((round + i) * 0.618) % 1.0;
      final color = colors[(round + i) % colors.length];
      final x = _place(spot.x, size) + (odd - 0.5) * size.width * 0.07;
      final top = size.height * (0.28 + 0.25 * odd);
      // Brighter than the drawings that stay, as each is gone in a moment.
      final a = math.min(1.0, _alphaAt(x, size) * 2);
      if (part < _climbs) {
        double y(double t) =>
            size.height + r - (size.height + r - top) * t * (2 - t);
        final t = part / _climbs;
        for (var k = 1; k <= 8; k++) {
          final before = t - k * 0.035;
          if (before < 0) break;
          canvas.drawCircle(
            Offset(x + math.sin(k * 2.1 + part * 90) * k * 0.22, y(before)),
            r * 0.075 * (1 - k / 10),
            Paint()
              ..color = FestiveGlyphs.gold.withValues(alpha: a * (1 - k / 9)),
          );
        }
        _at(canvas, x, y(t), -math.pi / 2, () {
          FestiveGlyphs.rocket(canvas, r * 0.34, a, color, part * 60);
        });
      } else {
        _at(canvas, x, top, 0, () {
          FestiveGlyphs.explosion(
            canvas,
            r * (0.7 + 0.3 * spot.scale),
            a,
            color,
            colors[(round + i + 2) % colors.length],
            (part - _climbs) / (1 - _climbs),
          );
        });
      }
    }
  }

  static const _climbs = 0.38;

  void _hang(
    Canvas canvas,
    Size size,
    double r,
    void Function(int i, double r, double a) draw,
  ) {
    for (var i = 0; i < _count(size); i++) {
      final spot = _spots[i];
      final s = r * (0.6 + spot.scale * 0.4);
      final cord =
          math.min(size.height, 240) * (0.12 + 0.3 * ((spot.phase * 7) % 1.0));
      final angle =
          math.sin((animationValue * 2 + spot.phase) * 2 * math.pi) * 0.06;
      _at(canvas, _place(spot.x, size), 0, angle, () {
        canvas.drawLine(
          Offset.zero,
          Offset(0, cord),
          Paint()
            ..color = FestiveGlyphs.gold.withValues(
              alpha: _alphaAt(_place(spot.x, size), size) * 0.6,
            )
            ..strokeWidth = 1,
        );
        canvas.translate(0, cord + s * 0.8);
        draw(i, s, _alphaAt(_place(spot.x, size), size));
      });
    }
  }

  void _stand(
    Canvas canvas,
    Size size,
    double r,
    void Function(int i, double r, double a, double flicker) draw, {
    double every = 1,
  }) {
    final n = (_count(size) / every).ceil();
    for (var i = 0; i < n; i++) {
      final flicker =
          1 + math.sin((animationValue * 9 + i * 0.37) * 2 * math.pi) * 0.08;
      _at(
        canvas,
        size.width * (i + 0.5) / n,
        size.height - r * 1.05,
        0,
        () => draw(i, r, _alphaAt(size.width * (i + 0.5) / n, size), flicker),
      );
    }
  }

  void _swim(
    Canvas canvas,
    Size size,
    double r,
    void Function(int i, double r, double a) draw, {
    bool Function(int i)? isSlow,
  }) {
    // Room for the largest to be out of sight at either end.
    final margin = r * 3;
    for (var i = 0; i < _count(size); i++) {
      final spot = _spots[i];
      if (_isJellyfish(i)) {
        _hover(canvas, size, r * 1.2, spot, i == 2);
        continue;
      }
      final pose = swimPose(
        index: i,
        time: animationValue,
        start: spot.x,
        seed: spot.phase,
        slow: isSlow?.call(i) ?? false,
      );
      final x = pose.across * (size.width + margin * 2) - margin;
      _at(canvas, x, pose.down * size.height, pose.tilt, () {
        // Never quite edge on, which would leave nothing to draw.
        final facing = pose.facing.abs() < 0.1 ? 0.1 : pose.facing;
        canvas.scale(facing, 1);
        draw(i, r * spot.scale, _alphaAt(x, size));
      });
    }
  }

  void _hover(Canvas canvas, Size size, double r, _Spot spot, bool pink) {
    // The pink one, the only one on a phone, hangs beside the logo, clear of
    // the text; the other in the open water between.
    final place = switch (pink) {
      true => size.width < 600 ? 0.79 : 0.86,
      false => 0.46,
    };
    final pose = jellyfishPose(
      time: animationValue,
      start: textSide == TextDirection.rtl ? 1 - place : place,
      seed: spot.phase,
    );
    final x = pose.across * size.width;
    _at(canvas, x, pose.down * size.height, pose.tilt, () {
      FestiveGlyphs.jellyfish(
        canvas,
        r * (0.6 + 0.4 * spot.scale),
        _alphaAt(x, size),
        pink ? const Color(0xFFFF9EC4) : const Color(0xFFC7B2FF),
        pose.squeeze,
        pose.sway,
      );
    });
  }

  void _waves(Canvas canvas, Size size, double r) {
    for (var x = 0.0; x < size.width + r; x += r * 2) {
      _at(canvas, x, size.height, 0, () {
        FestiveGlyphs.waveScale(canvas, r, _alphaAt(x, size) * 0.6);
      });
    }
  }

  @override
  bool shouldRepaint(FestiveEffectPainter oldDelegate) =>
      motif != oldDelegate.motif ||
      animationValue != oldDelegate.animationValue ||
      opacity != oldDelegate.opacity ||
      textSide != oldDelegate.textSide;
}
