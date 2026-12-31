import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The outline of a passport stamp. The larger agencies each have their own,
/// so their stamps are told apart at a glance; every other agency, custom
/// ones included, gets [standard]. The shapes are the passport's own, not
/// the agencies' marks.
enum PassportStampShape {
  standard,
  seal,
  clipped,
  scalloped,
  arch,
  octagon,
  shield,
  block,
  hexagon,
  ticket;

  /// The shape for a certification's agency id.
  static PassportStampShape forAgency(String agencyId) =>
      switch (CertificationAgency.fromId(agencyId)) {
        CertificationAgency.padi => seal,
        CertificationAgency.ssi => clipped,
        CertificationAgency.naui => scalloped,
        CertificationAgency.sdi => arch,
        CertificationAgency.tdi => octagon,
        CertificationAgency.cmas => shield,
        CertificationAgency.gue => block,
        CertificationAgency.raid => hexagon,
        CertificationAgency.bsac => ticket,
        _ => standard,
      };

  /// The room the text keeps clear of the outline.
  EdgeInsets get padding => switch (this) {
    seal || octagon || clipped => const EdgeInsets.all(Spacing.s12),
    scalloped || ticket => const EdgeInsets.all(Spacing.s12),
    arch => const EdgeInsets.fromLTRB(
      Spacing.s8,
      Spacing.s24,
      Spacing.s8,
      Spacing.s8,
    ),
    shield => const EdgeInsets.fromLTRB(
      Spacing.s8,
      Spacing.s8,
      Spacing.s8,
      Spacing.s24,
    ),
    hexagon => const EdgeInsets.symmetric(
      horizontal: Spacing.s16,
      vertical: Spacing.s8,
    ),
    standard || block => const EdgeInsets.all(Spacing.s8),
  };

  /// The closed outline filling [r].
  Path outline(Rect r) {
    final Rect(:left, :top, :right, :bottom, :center) = r;
    switch (this) {
      case standard:
        return _rounded(r, Radii.r8);
      case seal:
        return _rounded(r, math.min(r.shortestSide / 3, Spacing.s40));
      case block:
        return Path()..addRect(r);
      case clipped:
        const c = Spacing.s24;
        return _polygon([
          Offset(left + c, top),
          Offset(right, top),
          Offset(right, bottom - c),
          Offset(right - c, bottom),
          Offset(left, bottom),
          Offset(left, top + c),
        ]);
      case octagon:
        final c = math.min(r.shortestSide / 4, Spacing.s32);
        return _polygon([
          Offset(left + c, top),
          Offset(right - c, top),
          Offset(right, top + c),
          Offset(right, bottom - c),
          Offset(right - c, bottom),
          Offset(left + c, bottom),
          Offset(left, bottom - c),
          Offset(left, top + c),
        ]);
      case hexagon:
        const c = Spacing.s16;
        return _polygon([
          Offset(left + c, top),
          Offset(right - c, top),
          Offset(right, center.dy),
          Offset(right - c, bottom),
          Offset(left + c, bottom),
          Offset(left, center.dy),
        ]);
      case arch:
        final rise = math.min(r.height / 3, Spacing.s40);
        return Path()
          ..moveTo(left, top + rise)
          ..quadraticBezierTo(left, top, center.dx, top)
          ..quadraticBezierTo(right, top, right, top + rise)
          ..lineTo(right, bottom)
          ..lineTo(left, bottom)
          ..close();
      case shield:
        final drop = math.min(r.height / 3, Spacing.s40);
        return Path()
          ..moveTo(left, top)
          ..lineTo(right, top)
          ..lineTo(right, bottom - drop)
          ..quadraticBezierTo(right, bottom - drop / 5, center.dx, bottom)
          ..quadraticBezierTo(left, bottom - drop / 5, left, bottom - drop)
          ..close();
      case ticket:
        const n = Spacing.s8;
        const notch = Radius.circular(n);
        return Path()
          ..moveTo(left + n, top)
          ..lineTo(right - n, top)
          ..arcToPoint(Offset(right, top + n), radius: notch, clockwise: false)
          ..lineTo(right, bottom - n)
          ..arcToPoint(
            Offset(right - n, bottom),
            radius: notch,
            clockwise: false,
          )
          ..lineTo(left + n, bottom)
          ..arcToPoint(
            Offset(left, bottom - n),
            radius: notch,
            clockwise: false,
          )
          ..lineTo(left, top + n)
          ..arcToPoint(Offset(left + n, top), radius: notch, clockwise: false)
          ..close();
      case scalloped:
        return _scallops(r);
    }
  }

  static Path _rounded(Rect r, double radius) =>
      Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));

  static Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);

  /// A wavy edge: whole bumps along each side, however long it is.
  static Path _scallops(Rect r) {
    const depth = Spacing.s4;
    const bump = Spacing.s16;
    final inner = r.deflate(depth);
    final corners = [
      inner.topLeft,
      inner.topRight,
      inner.bottomRight,
      inner.bottomLeft,
    ];
    final path = Path()..moveTo(inner.left, inner.top);
    for (var side = 0; side < 4; side++) {
      final from = corners[side];
      final along = corners[(side + 1) % 4] - from;
      final count = math.max(1, (along.distance / bump).round());
      final step = along / count.toDouble();
      // Outwards, going clockwise; the curve peaks halfway to its control.
      final out = Offset(along.dy, -along.dx) / along.distance * (depth * 2);
      for (var i = 0; i < count; i++) {
        final start = from + step * i.toDouble();
        final control = start + step / 2 + out;
        final end = start + step;
        path.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
      }
    }
    return path..close();
  }
}

/// [shape] drawn as a stamp's double frame in [color].
class PassportStampBorder extends ShapeBorder {
  final PassportStampShape shape;
  final Color color;

  const PassportStampBorder({required this.shape, required this.color});

  /// From the outer line to the inner one.
  static const double _gap = Spacing.s4;

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(_gap);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      shape.outline(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      shape.outline(rect.deflate(_gap));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = shape == PassportStampShape.block ? 2.5 : 1.5;
    canvas.drawPath(getOuterPath(rect), line);
    canvas.drawPath(getInnerPath(rect), line..strokeWidth = 0.75);
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is PassportStampBorder &&
      other.shape == shape &&
      other.color == color;

  @override
  int get hashCode => Object.hash(shape, color);
}
