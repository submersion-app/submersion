import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Small drawings for the festive motifs. Each is centred on the canvas
/// origin and reaches about [r] from it; [a] is its opacity.
abstract final class FestiveGlyphs {
  static const gold = Color(0xFFFFD54F);
  static const flame = Color(0xFFFFB300);
  static const red = Color(0xFFE53935);

  static Paint _fill(Color c, double a) =>
      Paint()..color = c.withValues(alpha: a);

  static Paint _line(Color c, double a, double w) => Paint()
    ..color = c.withValues(alpha: a)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w;

  static void glow(Canvas canvas, Offset at, double r, Color c, double a) {
    final rect = Rect.fromCircle(center: at, radius: r);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c.withValues(alpha: a),
            c.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  static void snowflake(Canvas canvas, double r, double a) {
    final paint = _line(Colors.white, a, math.max(1, r * 0.11));
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 3);
      canvas.drawLine(Offset.zero, Offset(0, -r), paint);
      for (final side in const [-1.0, 1.0]) {
        canvas.drawLine(
          Offset(0, -r * 0.5),
          Offset(side * r * 0.3, -r * 0.8),
          paint,
        );
      }
      canvas.restore();
    }
  }

  /// A rocket flying to the right, [flicker] driving the flame behind it.
  static void rocket(
    Canvas canvas,
    double r,
    double a,
    Color c,
    double flicker,
  ) {
    final fire = r * (0.9 + 0.25 * math.sin(flicker * 5));
    for (final (length, wide, color) in [
      (fire, 0.3, flame),
      (fire * 0.6, 0.17, const Color(0xFFFFF9C4)),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(-r * 0.6, -r * wide)
          ..quadraticBezierTo(
            -r * 0.6 - length * 0.5,
            -r * wide,
            -r * 0.6 - length,
            0,
          )
          ..quadraticBezierTo(
            -r * 0.6 - length * 0.5,
            r * wide,
            -r * 0.6,
            r * wide,
          )
          ..close(),
        _fill(color, a),
      );
    }
    // The stick it is planted by.
    canvas.drawLine(
      Offset(-r * 0.5, r * 0.34),
      Offset(-r * 1.7, r * 0.34),
      _line(const Color(0xFFBCAAA4), a, math.max(0.8, r * 0.1)),
    );
    final body = Rect.fromLTRB(-r * 0.6, -r * 0.3, r * 0.5, r * 0.3);
    canvas.drawRect(body, _fill(c, a));
    for (final x in const [-0.35, 0.1]) {
      canvas.drawRect(
        Rect.fromLTWH(r * x, body.top, r * 0.17, body.height),
        _fill(Colors.white, a),
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(r * 0.5, -r * 0.42)
        ..lineTo(r * 1.1, 0)
        ..lineTo(r * 0.5, r * 0.42)
        ..close(),
      _fill(gold, a),
    );
  }

  /// A rocket going off: a flash, then streaks shooting out in two colours
  /// that slow down, sink and die away as [open] runs from 0 to 1.
  static void explosion(
    Canvas canvas,
    double r,
    double a,
    Color c,
    Color inner,
    double open,
  ) {
    if (open < 0.25) {
      glow(canvas, Offset.zero, r * 1.5, Colors.white, a * (1 - open * 4));
    }
    glow(canvas, Offset.zero, r * 1.3, c, a * 0.45 * (1 - open));
    final out = Curves.easeOutCubic.transform(open);
    final tail = Curves.easeOutCubic.transform(math.max(0, open - 0.22));
    final fade = a * (1 - open * open * open);
    void ring(int rays, double reach, Color color, double turn) {
      final line = _line(color, fade, math.max(1.2, r * 0.07));
      for (var i = 0; i < rays; i++) {
        final way = Offset.fromDirection(
          turn + i * 2 * math.pi / rays,
          reach * (i.isEven ? 1 : 0.82),
        );
        final tip = way * out + Offset(0, r * 0.35 * open * open);
        canvas.drawLine(
          way * tail + Offset(0, r * 0.25 * open * open),
          tip,
          line,
        );
        // The tips crackle before they go out.
        final spark = open < 0.5 || (i + (open * 24).floor()).isEven;
        if (spark) {
          canvas.drawCircle(
            tip,
            math.max(1, r * 0.05),
            _fill(Color.lerp(color, Colors.white, 0.5)!, fade),
          );
        }
      }
    }

    ring(16, r, c, 0);
    ring(10, r * 0.6, inner, 0.3);
  }

  /// One burst of fireworks, opening as [open] runs from 0 to 1.
  static void firework(
    Canvas canvas,
    double r,
    double a,
    Color c,
    double open,
  ) {
    final reach = r * (0.35 + 0.65 * open);
    final fade = a * (1 - open * open * 0.7);
    glow(canvas, Offset.zero, reach, c, fade * 0.35);
    for (var i = 0; i < 12; i++) {
      final angle = i * math.pi / 6;
      final way = Offset(math.cos(angle), math.sin(angle));
      final tip = reach * (i.isEven ? 1 : 0.7);
      canvas.drawLine(
        way * tip * 0.45,
        way * tip * 0.85,
        _line(c, fade, math.max(1, r * 0.06)),
      );
      canvas.drawCircle(way * tip, math.max(1, r * 0.06), _fill(gold, fade));
    }
  }

  static void star(Canvas canvas, double r, double a, {int points = 5}) {
    final inner = points > 5 ? 0.5 : 0.42;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final d = i.isEven ? r : r * inner;
      final angle = -math.pi / 2 + i * math.pi / points;
      final p = Offset(math.cos(angle) * d, math.sin(angle) * d);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), _fill(gold, a));
  }

  static void egg(Canvas canvas, double r, double a, Color base, Color band) {
    final path = Path()
      ..moveTo(0, -r)
      ..cubicTo(r * 0.55, -r, r * 0.8, -r * 0.1, r * 0.76, r * 0.3)
      ..cubicTo(r * 0.7, r * 0.8, r * 0.35, r, 0, r)
      ..cubicTo(-r * 0.35, r, -r * 0.7, r * 0.8, -r * 0.76, r * 0.3)
      ..cubicTo(-r * 0.8, -r * 0.1, -r * 0.55, -r, 0, -r)
      ..close();
    canvas.drawPath(path, _fill(base, a));
    canvas.save();
    canvas.clipPath(path);
    final zigzag = Path()..moveTo(-r, r * 0.05);
    for (var i = 1; i <= 8; i++) {
      zigzag.lineTo(-r + i * r * 0.25, i.isOdd ? -r * 0.2 : r * 0.05);
    }
    canvas.drawPath(zigzag, _line(band, a, r * 0.14));
    canvas.drawLine(
      Offset(-r, r * 0.42),
      Offset(r, r * 0.42),
      _line(band, a, r * 0.16),
    );
    canvas.restore();
  }

  static void crescent(Canvas canvas, double r, double a) {
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)),
      Path()..addOval(
        Rect.fromCircle(center: Offset(r * 0.42, -r * 0.12), radius: r * 0.8),
      ),
    );
    canvas.drawPath(moon, _fill(gold, a));
  }

  static void fullMoon(Canvas canvas, double r, double a) {
    glow(canvas, Offset.zero, r * 1.7, const Color(0xFFFFF3C4), a * 0.5);
    canvas.drawCircle(Offset.zero, r, _fill(const Color(0xFFFFF3C4), a));
    final crater = _fill(const Color(0xFFE6D08A), a * 0.6);
    canvas.drawCircle(Offset(-r * 0.35, -r * 0.25), r * 0.2, crater);
    canvas.drawCircle(Offset(r * 0.3, r * 0.1), r * 0.26, crater);
    canvas.drawCircle(Offset(-r * 0.15, r * 0.5), r * 0.14, crater);
  }

  /// The metal and glass lantern of Ramadan and Eid.
  static void fanous(Canvas canvas, double r, double a) {
    glow(canvas, Offset(0, r * 0.15), r * 1.2, flame, a * 0.45);
    final metal = _fill(gold, a);
    canvas.drawCircle(Offset(0, -r * 0.88), r * 0.1, _line(gold, a, r * 0.07));
    canvas.drawPath(
      Path()
        ..moveTo(0, -r * 0.8)
        ..quadraticBezierTo(r * 0.12, -r * 0.5, r * 0.45, -r * 0.35)
        ..lineTo(-r * 0.45, -r * 0.35)
        ..quadraticBezierTo(-r * 0.12, -r * 0.5, 0, -r * 0.8)
        ..close(),
      metal,
    );
    final glass = Path()
      ..moveTo(-r * 0.4, -r * 0.3)
      ..lineTo(r * 0.4, -r * 0.3)
      ..lineTo(r * 0.55, r * 0.15)
      ..lineTo(r * 0.32, r * 0.7)
      ..lineTo(-r * 0.32, r * 0.7)
      ..lineTo(-r * 0.55, r * 0.15)
      ..close();
    canvas.drawPath(glass, _fill(const Color(0xFFFF8F00), a * 0.75));
    canvas.drawPath(glass, _line(gold, a, r * 0.07));
    canvas.drawLine(
      Offset(0, -r * 0.3),
      Offset(0, r * 0.7),
      _line(gold, a, r * 0.05),
    );
    canvas.drawRect(
      Rect.fromLTRB(-r * 0.42, r * 0.72, r * 0.42, r * 0.92),
      metal,
    );
  }

  /// The round paper lantern with a tassel.
  static void paperLantern(Canvas canvas, double r, double a, Color paper) {
    glow(canvas, Offset(0, -r * 0.1), r * 1.3, paper, a * 0.4);
    final body = Rect.fromCenter(
      center: Offset(0, -r * 0.12),
      width: r * 1.6,
      height: r * 1.2,
    );
    canvas.drawOval(body, _fill(paper, a));
    final rib = _line(gold, a * 0.7, math.max(0.7, r * 0.05));
    canvas.drawOval(
      Rect.fromCenter(center: body.center, width: r * 0.8, height: r * 1.2),
      rib,
    );
    canvas.drawLine(body.topCenter, body.bottomCenter, rib);
    final cap = _fill(gold, a);
    for (final y in [body.top, body.bottom]) {
      canvas.drawRect(
        Rect.fromCenter(center: Offset(0, y), width: r * 0.7, height: r * 0.16),
        cap,
      );
    }
    for (final dx in const [-0.14, 0.0, 0.14]) {
      canvas.drawLine(
        Offset(dx * r, body.bottom + r * 0.1),
        Offset(dx * r, r),
        _line(gold, a, math.max(0.8, r * 0.06)),
      );
    }
  }

  static void _flame(Canvas canvas, Offset base, double h, double a) {
    glow(canvas, base.translate(0, -h * 0.45), h * 1.5, flame, a * 0.55);
    Path drop(double k) => Path()
      ..moveTo(base.dx, base.dy - h * k)
      ..quadraticBezierTo(
        base.dx + h * 0.5 * k,
        base.dy - h * 0.25 * k,
        base.dx,
        base.dy,
      )
      ..quadraticBezierTo(
        base.dx - h * 0.5 * k,
        base.dy - h * 0.25 * k,
        base.dx,
        base.dy - h * k,
      )
      ..close();
    canvas.drawPath(drop(1), _fill(flame, a));
    canvas.drawPath(drop(0.55), _fill(const Color(0xFFFFF8E1), a));
  }

  /// The clay oil lamp of Diwali; [flicker] is around 1.
  static void diya(Canvas canvas, double r, double a, double flicker) {
    _flame(canvas, Offset(0, r * 0.05), r * 0.95 * flicker, a);
    canvas.drawPath(
      Path()
        ..moveTo(-r, 0)
        ..quadraticBezierTo(0, r * 0.3, r, 0)
        ..quadraticBezierTo(r * 0.7, r * 0.85, 0, r * 0.85)
        ..quadraticBezierTo(-r * 0.7, r * 0.85, -r, 0)
        ..close(),
      _fill(const Color(0xFFD8643A), a),
    );
    for (final dx in const [-0.45, 0.0, 0.45]) {
      canvas.drawCircle(
        Offset(dx * r, r * (0.5 - dx.abs() * 0.15)),
        r * 0.08,
        _fill(gold, a),
      );
    }
  }

  /// Nine candles on one stand, the middle one raised.
  static void nineCandles(Canvas canvas, double r, double a, double flicker) {
    final arm = _line(gold, a, math.max(1.2, r * 0.07));
    for (var i = 1; i <= 4; i++) {
      final w = i * r * 0.3;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(0, -r * 0.05),
          width: w * 2,
          height: i * r * 0.32,
        ),
        0,
        math.pi,
        false,
        arm,
      );
    }
    canvas.drawLine(Offset(0, -r * 0.25), Offset(0, r * 0.9), arm);
    canvas.drawLine(Offset(-r * 0.4, r * 0.92), Offset(r * 0.4, r * 0.92), arm);
    for (var i = -4; i <= 4; i++) {
      final foot = i == 0 ? -r * 0.25 : -r * 0.05;
      final top = foot - r * 0.35;
      canvas.drawLine(
        Offset(i * r * 0.3, foot),
        Offset(i * r * 0.3, top),
        _line(Colors.white, a, math.max(1.5, r * 0.1)),
      );
      _flame(canvas, Offset(i * r * 0.3, top - r * 0.03), r * 0.3 * flicker, a);
    }
  }

  /// A fish swimming to the right.
  static void fish(Canvas canvas, double r, double a, Color c) {
    canvas.drawPath(
      Path()
        ..moveTo(r, 0)
        ..quadraticBezierTo(r * 0.3, -r * 0.65, -r * 0.5, 0)
        ..quadraticBezierTo(r * 0.3, r * 0.65, r, 0)
        ..close()
        ..moveTo(-r * 0.35, 0)
        ..lineTo(-r, -r * 0.42)
        ..lineTo(-r * 0.8, 0)
        ..lineTo(-r, r * 0.42)
        ..close(),
      _fill(c, a),
    );
    canvas.drawCircle(
      Offset(r * 0.6, -r * 0.08),
      r * 0.08,
      _fill(const Color(0xFF08243A), a),
    );
  }

  /// A sea turtle seen from above, swimming to the right.
  static void turtle(Canvas canvas, double r, double a, double stroke) {
    final skin = _fill(const Color(0xFFA5D6A7), a);
    void limb(double x, double y, double angle, double length) {
      for (final side in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(x * r, side * y * r);
        canvas.rotate(side * (angle + stroke * 0.2));
        canvas.drawOval(
          Rect.fromLTWH(-length * r, -r * 0.12, length * r, r * 0.26),
          skin,
        );
        canvas.restore();
      }
    }

    limb(0.4, 0.3, -0.95, 0.85);
    limb(-0.4, 0.25, -0.6, 0.45);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(r * 0.78, 0),
        width: r * 0.5,
        height: r * 0.34,
      ),
      skin,
    );
    final shell = Rect.fromCenter(
      center: Offset.zero,
      width: r * 1.3,
      height: r * 0.98,
    );
    canvas.drawOval(shell, _fill(const Color(0xFF2E7D32), a));
    final seam = _line(const Color(0xFFA5D6A7), a, math.max(0.8, r * 0.05));
    canvas.drawOval(shell.deflate(r * 0.2), seam);
    for (final dx in const [-0.22, 0.0, 0.22]) {
      canvas.drawLine(
        Offset(dx * r, -r * 0.42),
        Offset(dx * r, r * 0.42),
        seam,
      );
    }
  }

  /// A jellyfish hanging upright. [squeeze] runs from 0, its bell spread, to 1,
  /// its bell drawn together; [sway] from -1 to 1 bends its tentacles.
  static void jellyfish(
    Canvas canvas,
    double r,
    double a,
    Color c,
    double squeeze,
    double sway,
  ) {
    final wide = r * (0.85 - 0.22 * squeeze);
    final top = -r * (0.75 + 0.15 * squeeze);
    final thin = _line(c, a * 0.9, math.max(0.9, r * 0.06));
    for (var i = 0; i < 5; i++) {
      final from = (i - 2) / 2.4;
      final length = r * (0.95 + 0.25 * (i.isEven ? 1 : 0) + 0.2 * squeeze);
      final bend = r * 0.2 * sway * (i.isEven ? 1 : -1);
      canvas.drawPath(
        Path()
          ..moveTo(from * wide, 0)
          ..cubicTo(
            from * wide + bend,
            length * 0.35,
            from * wide * 0.8 - bend,
            length * 0.7,
            from * wide * 0.8 + r * 0.12 * sway,
            length,
          ),
        thin,
      );
    }
    final bell = Path()
      ..moveTo(-wide, 0)
      ..cubicTo(-wide, top * 1.25, wide, top * 1.25, wide, 0);
    const scallops = 4;
    for (var i = 0; i < scallops; i++) {
      final step = wide * 2 / scallops;
      bell.quadraticBezierTo(
        wide - step * (i + 0.5),
        r * 0.2,
        wide - step * (i + 1),
        0,
      );
    }
    bell.close();
    canvas.drawPath(bell, _fill(c, a * 0.9));
    // Light through the bell.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-wide * 0.25, top * 0.5),
        width: wide * 0.7,
        height: r * 0.32,
      ),
      _fill(const Color(0xFFFFFFFF), a * 0.45),
    );
  }

  /// One scale of the Japanese wave pattern: nested half circles standing on
  /// the origin.
  static void waveScale(Canvas canvas, double r, double a) {
    for (final k in const [1.0, 0.7, 0.4]) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: r * k),
        math.pi,
        math.pi,
        false,
        _line(Colors.white, a, math.max(1, r * 0.08)),
      );
    }
  }
}
