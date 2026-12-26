import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The snow on the logo at one moment: it settles, until the logo shakes it
/// off and it starts again.
@immutable
class SnowMoment {
  const SnowMoment._({this.depth = 0, this.angle = 0, this.fall});

  /// The moment at [time], in ocean cycles of ten seconds. Null (nothing may
  /// move) is a moment without snow.
  factory SnowMoment.at(double? time) {
    if (time == null) return const SnowMoment._();
    final now = time % _period;
    final shaken = (now - _shakes) / _shake;
    final shaking = shaken > 0 && shaken < 1;
    final fallen = (now - _shakes - _shake * 0.3) / _falls;
    return SnowMoment._(
      depth: fallen >= 0
          ? 0
          : ((now - _starts) / _settles).clamp(0.0, 1.0).toDouble(),
      angle: shaking
          ? 0.2 * math.sin(shaken * 10 * math.pi) * math.sin(shaken * math.pi)
          : 0,
      fall: fallen >= 0 && fallen < 1 ? fallen : null,
    );
  }

  static const _period = 3.6;
  static const _starts = 0.1;
  static const _settles = 2.6;
  static const _shakes = 2.9;
  static const _shake = 0.12;
  static const _falls = 0.12;

  /// How much of the cap has settled, from 0 to 1.
  final double depth;

  /// How far the logo is turned as it shakes, in radians.
  final double angle;

  /// How far the shaken off snow has fallen, from 0 to 1, or null when none
  /// is falling.
  final double? fall;
}

/// Paints the snow of [moment] over the logo.
class LogoSnowPainter extends CustomPainter {
  const LogoSnowPainter(this.moment);

  final SnowMoment moment;

  static const _snow = Color(0xFFFFFFFF);
  static const _shade = Color(0xFFCFE3F1);

  /// The cap from left to right: how high the snow lies and how far it hangs
  /// over the edge, as shares of its full depth.
  static const _cap = [
    (high: 0.35, low: 0.55),
    (high: 0.75, low: 0.95),
    (high: 1.0, low: 0.45),
    (high: 0.85, low: 0.7),
    (high: 1.0, low: 0.35),
    (high: 0.7, low: 1.0),
    (high: 0.4, low: 0.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (moment.depth > 0) _settled(canvas, size, moment.depth);
    final fall = moment.fall;
    if (fall != null) _falling(canvas, size, fall);
  }

  void _settled(Canvas canvas, Size size, double depth) {
    final high = size.height * 0.15 * depth;
    final low = size.height * 0.2 * depth;
    final step = size.width / _cap.length;
    // It covers the middle first and reaches the edges as it grows.
    final reach = 0.35 + 0.65 * math.min(1, depth * 2);
    double x(double at) => size.width / 2 + (at - size.width / 2) * reach;

    Path cap(double hang) {
      final path = Path()..moveTo(x(0), 1);
      for (var i = 0; i < _cap.length; i++) {
        path.quadraticBezierTo(
          x(step * (i + 0.5)),
          1 - high * _cap[i].high * 1.5,
          x(step * (i + 1)),
          1 - (i == _cap.length - 1 ? 0 : high * 0.55),
        );
      }
      for (var i = _cap.length - 1; i >= 0; i--) {
        path.quadraticBezierTo(
          x(step * (i + 0.5)),
          1 + low * _cap[i].low * hang * 1.6,
          x(step * i),
          1 + (i == 0 ? 0 : low * 0.3 * hang),
        );
      }
      return path..close();
    }

    canvas.drawPath(cap(1), Paint()..color = _shade);
    canvas.drawPath(cap(0.75), Paint()..color = _snow);
  }

  /// Clumps thrown to both sides, which then drop.
  void _falling(Canvas canvas, Size size, double fall) {
    final paint = Paint()
      ..color = _snow.withValues(alpha: 1 - fall * fall * fall);
    const clumps = 14;
    for (var i = 0; i < clumps; i++) {
      final from = (i + 0.5) / clumps;
      final odd = (i * 0.618) % 1.0;
      canvas.drawCircle(
        Offset(
          size.width * (from + (from - 0.5) * (0.6 + odd) * fall),
          size.height * (-0.06 + (1.3 + 0.4 * odd) * fall * fall) -
              size.height * 0.35 * odd * math.sin(fall * math.pi),
        ),
        size.width * (0.03 + 0.045 * odd),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(LogoSnowPainter oldDelegate) =>
      moment.depth != oldDelegate.moment.depth ||
      moment.fall != oldDelegate.moment.fall;
}
