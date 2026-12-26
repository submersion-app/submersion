import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_glyphs.dart';

/// What the stray rocket of New Year does to the logo at one moment. Each part
/// runs from 0 to 1, and is null while it is not its turn.
@immutable
class RocketMoment {
  const RocketMoment._({this.flight, this.stuck, this.blast, this.back = 1});

  /// The moment at [time], in ocean cycles of ten seconds. Null (nothing may
  /// move) is a moment without a rocket.
  factory RocketMoment.at(double? time) {
    if (time == null) return const RocketMoment._();
    var since = time % _period - _start;
    if (since < 0) return const RocketMoment._();
    if (since < _flies) return RocketMoment._(flight: since / _flies);
    since -= _flies;
    if (since < _sticks) return RocketMoment._(stuck: since / _sticks);
    since -= _sticks;
    if (since < _blasts) return RocketMoment._(blast: since / _blasts, back: 0);
    since -= _blasts;
    return RocketMoment._(back: (since / _returns).clamp(0.0, 1.0).toDouble());
  }

  static const _period = 3.0;
  static const _start = 0.4;
  static const _flies = 0.13;
  static const _sticks = 0.13;
  static const _blasts = 0.26;
  static const _returns = 0.09;

  /// The rocket on its way to the logo.
  final double? flight;

  /// The rocket caught in the logo, its fuse still burning.
  final double? stuck;

  /// The logo in pieces.
  final double? blast;

  /// How much of the logo is back, from 0 to 1.
  final double back;

  /// How far the logo is turned as the caught rocket tugs at it, in radians.
  double get angle {
    final stuck = this.stuck;
    if (stuck == null) return 0;
    return (0.04 + 0.12 * stuck) * math.sin(stuck * 18 * math.pi);
  }

  /// How large the logo is: it swells before it bursts, and comes back with a
  /// bounce.
  double get scale {
    final stuck = this.stuck;
    if (stuck != null) return 1 + 0.16 * stuck * stuck;
    return back <= 0 ? 0 : Curves.elasticOut.transform(back);
  }
}

/// Paints the rocket over a banner whose logo closes it at the trailing edge,
/// centred [logoInset] from there.
class LogoRocketPainter extends CustomPainter {
  LogoRocketPainter({
    required this.time,
    required this.direction,
    required this.logoInset,
  }) : super(repaint: time);

  final ValueListenable<double?> time;
  final TextDirection direction;
  final double logoInset;

  static const _length = 17.0;

  @override
  void paint(Canvas canvas, Size size) {
    final moment = RocketMoment.at(time.value);
    final flight = moment.flight;
    final stuck = moment.stuck;
    final blast = moment.blast;
    if (flight == null && stuck == null && blast == null) return;
    canvas.save();
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final logo = Offset(size.width - logoInset, size.height / 2);
    if (blast != null) {
      if (blast < 0.2) {
        FestiveGlyphs.glow(
          canvas,
          logo,
          size.height * (1 + blast * 12),
          Colors.white,
          1 - blast / 0.2,
        );
      }
    } else {
      final along = flight ?? 1;
      final from = Offset(
        logo.dx - math.min(size.width * 0.5, 420),
        size.height + _length,
      );
      final over = Offset(logo.dx - 110, -size.height * 0.45);
      final to = logo + const Offset(-14, -2);
      Offset at(double t) =>
          from * ((1 - t) * (1 - t)) + over * (2 * t * (1 - t)) + to * (t * t);
      if (flight != null) {
        for (var i = 1; i <= 14; i++) {
          final t = along - i * 0.025;
          if (t < 0) break;
          canvas.drawCircle(
            at(t) + Offset(0, i * 0.5 * math.sin(i * 2.4 + along * 40)),
            2.6 * (1 - i / 16),
            Paint()
              ..color = (i.isEven ? FestiveGlyphs.gold : FestiveGlyphs.flame)
                  .withValues(alpha: 1 - i / 15),
          );
        }
      }
      final heading = at(along) - at(along - 0.02);
      canvas.translate(at(along).dx, at(along).dy);
      canvas.rotate(heading.direction + moment.angle * 2);
      FestiveGlyphs.rocket(
        canvas,
        _length,
        1,
        FestiveGlyphs.red,
        (along + (stuck ?? 0)) * 30,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoRocketPainter oldDelegate) =>
      time != oldDelegate.time ||
      direction != oldDelegate.direction ||
      logoInset != oldDelegate.logoInset;
}

/// Paints the pieces of [logo] flying from where it was, the whole of the
/// canvas, over a [screen] far larger than that.
class LogoBlastPainter extends CustomPainter {
  LogoBlastPainter({
    required this.time,
    required this.logo,
    required this.screen,
    required this.direction,
  }) : super(repaint: time);

  final ValueListenable<double?> time;

  /// Null until it is loaded: then only sparks fly.
  final ui.Image? logo;
  final Size screen;
  final TextDirection direction;

  static const _cells = 4;

  /// Two numbers from 0 to 1 for each piece, the same in every frame.
  static final _odds = () {
    final random = math.Random(11);
    return [
      for (var i = 0; i < _cells * _cells * 2; i++)
        (random.nextDouble(), random.nextDouble()),
    ];
  }();
  static const _colors = [
    FestiveGlyphs.gold,
    Color(0xFFFF5252),
    Color(0xFF69F0AE),
    Color(0xFF40C4FF),
    Color(0xFFFFFFFF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final blast = RocketMoment.at(time.value).blast;
    if (blast == null) return;
    final into = direction == TextDirection.ltr ? -1.0 : 1.0;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    _sparks(canvas, blast);
    final logo = this.logo;
    if (logo != null) _pieces(canvas, size, logo, blast, into);
    canvas.restore();
  }

  void _sparks(Canvas canvas, double blast) {
    final out = Curves.easeOutCubic.transform(blast);
    final reach = math.min(screen.shortestSide * 0.6, 420.0);
    const sparks = 60;
    for (var i = 0; i < sparks; i++) {
      final odd = (i * 0.618) % 1.0;
      final way = Offset.fromDirection(
        i * 2 * math.pi / sparks * 7,
        reach * (0.25 + 0.75 * odd),
      );
      final paint = Paint()
        ..color = _colors[i % _colors.length].withValues(
          alpha: (1 - blast) * (1 - blast * 0.3),
        )
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      final drop = Offset(0, 160 * blast * blast);
      canvas.drawLine(way * out * 0.88 + drop * 0.9, way * out + drop, paint);
    }
  }

  void _pieces(
    Canvas canvas,
    Size size,
    ui.Image logo,
    double blast,
    double into,
  ) {
    final cell = size.width / _cells;
    final source = Offset.zero & Size(logo.width + 0.0, logo.height + 0.0);
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.white.withValues(
        alpha: ((1 - blast) / 0.2).clamp(0.0, 1.0).toDouble(),
      );
    final out = Curves.easeOut.transform(blast);
    for (var i = 0; i < _cells * _cells * 2; i++) {
      final column = (i ~/ 2) % _cells;
      final row = i ~/ 2 ~/ _cells;
      final middle =
          Offset(column + 0.5, row + 0.5) * cell - size.center(Offset.zero);
      final (odd, other) = _odds[i];
      // The logo sits in a corner: most of the screen lies on one side of it
      // and below.
      final across = into * screen.width * (odd * 1.05 - 0.1) * out;
      final down =
          screen.height * (0.35 + 0.8 * other) * blast * blast -
          90 * odd * math.sin(blast * math.pi);
      canvas.save();
      canvas.translate(middle.dx + across, middle.dy + down);
      canvas.rotate((odd - 0.5) * 16 * blast);
      canvas.scale(1 + 1.6 * other * out);
      final half = cell / 2;
      final corner = i.isEven ? -half : half;
      canvas.clipPath(
        Path()
          ..moveTo(-half, half)
          ..lineTo(half, -half)
          ..lineTo(corner, corner)
          ..close(),
      );
      canvas.drawImageRect(
        logo,
        source,
        (-middle - size.center(Offset.zero)) & size,
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(LogoBlastPainter oldDelegate) =>
      time != oldDelegate.time ||
      logo != oldDelegate.logo ||
      screen != oldDelegate.screen ||
      direction != oldDelegate.direction;
}
