import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Where the shark that eats the logo is at one moment. Distances are in
/// logical pixels from the logo's centre, along the way it swims.
@immutable
class SharkMoment {
  const SharkMoment._({this.jaw, this.way = 0, this.regrown = 1});

  /// The moment at [time], in ocean cycles of ten seconds, of a shark that
  /// sets out [distance] before the logo. Null (nothing may move) is a moment
  /// without a shark.
  factory SharkMoment.at(double? time, {required double distance}) {
    if (time == null) return const SharkMoment._();
    final since = time % _period - _start;
    if (since < 0) return const SharkMoment._();
    if (since < _approach + _lunge) {
      // However wide the banner, the lunge is the same.
      final jaw = since < _approach
          ? -distance + (distance + _lungeFrom) * since / _approach
          : _lungeFrom + (_to - _lungeFrom) * (since - _approach) / _lunge;
      return SharkMoment._(
        jaw: jaw,
        way: (1 + jaw / distance).clamp(0.0, 1.0).toDouble(),
      );
    }
    final back = (since - _approach - _lunge - _gone) / _regrow;
    return SharkMoment._(regrown: back.clamp(0.0, 1.0).toDouble());
  }

  static const _period = 3.0;
  static const _start = 0.3;
  static const _approach = 0.4;
  static const _lunge = 0.1;
  static const _gone = 0.25;
  static const _regrow = 0.05;

  static const _lungeFrom = -110.0;
  static const _to = 190.0;

  /// The corner of its mouth, or null while there is no shark.
  final double? jaw;

  /// How much of the way to the logo is behind it, from 0 to 1.
  final double way;

  /// How much of an eaten logo is back, from 0 to 1.
  final double regrown;

  /// It comes from behind, and is in front of the banner's content for the
  /// last third of the way.
  bool get inFront => way >= _front;
  static const _front = 2 / 3;

  /// How near it has come, from 0 (far off) to 1. It grows the faster the
  /// nearer it is, and until it bites, so that it never seems to stand still.
  double get nearness => math.pow((way / 0.95).clamp(0.0, 1.0), 1.5).toDouble();

  /// How clear it is in the water, from 0 to 1, which it is once in front.
  double get clearness =>
      math.pow((way / _front).clamp(0.0, 1.0), 1.5).toDouble();

  /// How wide the mouth is open, from 0 to 1.
  double get gape {
    final jaw = this.jaw;
    if (jaw == null) return 0;
    if (jaw < 0) return ((jaw + 130) / 80).clamp(0.0, 1.0).toDouble();
    return (1 - jaw / 30).clamp(0.0, 1.0).toDouble();
  }
}

/// Cuts from the logo what the shark has eaten.
class SharkBiteClipper extends CustomClipper<Path> {
  SharkBiteClipper({
    required this.time,
    required this.direction,
    required this.distance,
  }) : super(reclip: time);

  final ValueListenable<double?> time;

  /// How far before the logo the shark sets out.
  final double distance;
  final TextDirection direction;

  @override
  Path getClip(Size size) {
    final whole = Path()..addRect(Offset.zero & size);
    final moment = SharkMoment.at(time.value, distance: distance);
    final jaw = moment.jaw;
    final centre = size.center(Offset.zero);
    if (jaw == null) {
      if (moment.regrown >= 1) return whole;
      return Path()..addOval(
        Rect.fromCircle(
          center: centre,
          radius: moment.regrown * size.longestSide * 0.75,
        ),
      );
    }
    if (jaw <= -size.width / 2) return whole;
    if (jaw >= size.width / 2) return Path();
    // A ragged edge, one tooth mark after the other.
    final forward = direction == TextDirection.ltr ? 1.0 : -1.0;
    const marks = 5;
    final path = Path()..moveTo(centre.dx + jaw * forward, 0);
    for (var i = 0; i < marks; i++) {
      path
        ..lineTo(
          centre.dx + (jaw + 5) * forward,
          size.height * (i + 0.5) / marks,
        )
        ..lineTo(centre.dx + jaw * forward, size.height * (i + 1) / marks);
    }
    final edge = centre.dx + size.width * forward;
    return path
      ..lineTo(edge, size.height)
      ..lineTo(edge, 0)
      ..close();
  }

  @override
  bool shouldReclip(SharkBiteClipper oldClipper) =>
      time != oldClipper.time ||
      direction != oldClipper.direction ||
      distance != oldClipper.distance;
}

/// Paints the shark over a banner whose logo closes it at the trailing edge,
/// centred [logoInset] from there. One painter behind the banner's content
/// and one [inFront] of it share the way: the shark comes from behind.
class LogoSharkPainter extends CustomPainter {
  LogoSharkPainter({
    required this.time,
    required this.direction,
    required this.logoInset,
    required this.inFront,
  }) : super(repaint: time);

  /// How far before the logo the shark sets out in a banner [width] wide: at
  /// the edge across from it, its snout just out of sight.
  static double distanceIn(double width, double logoInset) =>
      width - logoInset + _length * _farScale;

  final ValueListenable<double?> time;
  final TextDirection direction;
  final double logoInset;
  final bool inFront;

  static const _length = 58.0;
  static const _farScale = 0.18;
  static const _farAlpha = 0.12;
  static const _back = Color(0xFF607D8B);
  static const _belly = Color(0xFFE3EAED);
  static const _dark = Color(0xFF1C2B33);

  @override
  void paint(Canvas canvas, Size size) {
    final now = time.value;
    final moment = SharkMoment.at(
      now,
      distance: distanceIn(size.width, logoInset),
    );
    final jaw = moment.jaw;
    if (now == null || jaw == null || moment.inFront != inFront) return;
    canvas.save();
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    // Tiny and all but unseen far off, then ever larger and clearer.
    final near = moment.nearness;
    canvas.translate(size.width - logoInset + jaw, size.height / 2);
    final scale = _length * (_farScale + (1 - _farScale) * near);
    canvas.scale(scale);
    final clear = moment.clearness;
    if (clear < 1) {
      canvas.saveLayer(
        const Rect.fromLTRB(-3, -1.2, 1.5, 1.2),
        Paint()
          ..color = Colors.white.withValues(
            alpha: _farAlpha + (1 - _farAlpha) * clear,
          ),
      );
    }
    _shark(canvas, moment.gape, math.sin(now * 2 * math.pi * 14));
    if (clear < 1) canvas.restore();
    canvas.restore();
  }

  /// A shark in units of its head, swimming right, the corner of its mouth on
  /// the origin.
  static void _shark(Canvas canvas, double gape, double sway) {
    final back = Paint()..color = _back;
    final belly = Paint()..color = _belly;
    final dark = Paint()..color = _dark;

    // Tail fin, narrower as it swings away.
    final tail = 1 - 0.25 * (sway + 1) / 2;
    canvas.drawPath(
      Path()
        ..moveTo(-1.95, 0)
        ..lineTo(-1.95 - 0.6 * tail, -0.58)
        ..quadraticBezierTo(-2.2, -0.1, -1.95 - 0.42 * tail, 0.42)
        ..close(),
      back,
    );
    // Back fin.
    canvas.drawPath(
      Path()
        ..moveTo(-0.45, -0.4)
        ..quadraticBezierTo(-0.8, -0.62, -1.02, -0.64)
        ..quadraticBezierTo(-0.95, -0.5, -1.05, -0.3)
        ..close(),
      back,
    );

    // The lower jaw drops, the snout lifts.
    canvas.save();
    canvas.rotate(0.62 * gape);
    canvas.drawPath(
      Path()
        ..moveTo(-0.45, 0.36)
        ..quadraticBezierTo(0.3, 0.42, 0.74, 0.03)
        ..lineTo(-0.1, 0)
        ..close(),
      belly,
    );
    _teeth(canvas, from: 0.16, to: 0.68, up: true);
    canvas.restore();

    final body = Path()
      ..moveTo(-0.05, -0.44)
      ..cubicTo(-0.8, -0.56, -1.4, -0.16, -2.05, -0.05)
      ..lineTo(-2.05, 0.05)
      ..cubicTo(-1.4, 0.2, -0.8, 0.52, -0.25, 0.4)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(body, back);
    canvas.save();
    canvas.clipPath(body);
    canvas.drawPath(
      Path()
        ..moveTo(0.1, 0.02)
        ..quadraticBezierTo(-0.9, 0.16, -2.05, 0.03)
        ..lineTo(-2.05, 0.7)
        ..lineTo(0.1, 0.7)
        ..close(),
      belly,
    );
    canvas.restore();

    canvas.save();
    canvas.rotate(-0.45 * gape);
    _teeth(canvas, from: 0.16, to: 0.8, up: false);
    canvas.drawPath(
      Path()
        ..moveTo(-0.5, -0.4)
        ..quadraticBezierTo(0.45, -0.58, 1.0, -0.12)
        ..quadraticBezierTo(0.98, 0, 0.8, 0)
        ..lineTo(-0.12, 0.06)
        ..close(),
      back,
    );
    canvas.drawCircle(const Offset(0.36, -0.2), 0.06, belly);
    canvas.drawCircle(const Offset(0.38, -0.19), 0.04, dark);
    canvas.restore();

    // Gills and side fin.
    final gill = Paint()
      ..color = _dark.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.03;
    for (final x in const [-0.34, -0.45, -0.56]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, -0.18)
          ..quadraticBezierTo(x - 0.07, -0.02, x, 0.12),
        gill,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(-0.55, 0.2)
        ..quadraticBezierTo(-0.85, 0.42, -1.12, 0.6 + 0.05 * sway)
        ..quadraticBezierTo(-1.0, 0.36, -0.9, 0.2)
        ..close(),
      back,
    );
  }

  static void _teeth(
    Canvas canvas, {
    required double from,
    required double to,
    required bool up,
  }) {
    const count = 6;
    final width = (to - from) / count;
    final height = up ? -0.11 : 0.12;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = from + i * width;
      path
        ..moveTo(x, up ? 0.02 : -0.02)
        ..lineTo(x + width / 2, height)
        ..lineTo(x + width, up ? 0.02 : -0.02)
        ..close();
    }
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(LogoSharkPainter oldDelegate) =>
      time != oldDelegate.time ||
      direction != oldDelegate.direction ||
      logoInset != oldDelegate.logoInset ||
      inFront != oldDelegate.inFront;
}
