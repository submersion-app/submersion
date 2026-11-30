import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';

/// One piece as the behind view draws it.
class TrimBehindMark {
  const TrimBehindMark({
    required this.elementId,
    required this.kind,
    required this.centre,
    required this.radius,
    required this.side,
    required this.kg,
    required this.half,
    required this.draggable,
  });

  final String elementId;
  final TrimElementKind kind;

  /// Where it sits before the lean; see [TrimBehindGeometry.toScreen].
  final Offset centre;
  final double radius;

  /// The side it is drawn on: centre only for a cylinder on the back.
  final TrimLateral side;

  /// The in-water weight it carries here: half the piece's when [half].
  final double kg;

  /// One of the two halves of a piece carried on both sides.
  final bool half;

  /// Whether dragging it across moves the piece to the other side: it sits
  /// on a spot that has sides.
  final bool draggable;
}

/// The behind view's layout (issue #5028): the diver seen from the fins,
/// back up, leaning with roll, so which side is heavy, and by which pieces,
/// shows at a glance.
///
/// It draws only what roll depends on: cylinders, for orientation and
/// sidemount, and every piece on a spot that has sides. A piece carried on
/// both sides is drawn as two halves. Centred gear (backplate lead, a
/// wing) cannot roll the diver and is left to the side view.
///
/// The drawing is fitted to what the rig carries, so a pocket rig fills
/// the width as a sidemount rig does, and its scale allows for the largest
/// lean, so it never changes as pieces change sides.
class TrimBehindGeometry {
  factory TrimBehindGeometry({
    required Rect box,
    required TrimScene scene,
    required TrimResult result,
    TrimPose pose = TrimPose.standard,
  }) {
    final h = scene.body.heightM;
    final placed = _place(scene, pose);

    // The drawing's half width and half depth in metres: the torso at
    // least, out to the furthest piece (a cylinder's whole round), grown to
    // hold it at the largest lean.
    var halfW = _silhouetteHalfWidthOfHeight * h;
    var halfD = _silhouetteHalfDepthOfHeight * h;
    for (final p in placed) {
      final r = p.element.kind == TrimElementKind.tank ? kCylinderRadiusM : 0;
      halfW = math.max(halfW, p.lateralM.abs() + r);
      halfD = math.max(halfD, p.zM.abs() + r);
    }
    const lean = kMaxRollTiltDeg * math.pi / 180;
    final leanW = halfW * math.cos(lean) + halfD * math.sin(lean);
    final leanD = halfD * math.cos(lean) + halfW * math.sin(lean);
    final scale = math.max(
      0.0,
      [
        (box.width - 2 * (labelColumnOf(box.width) + labelLane)) / (2 * leanW),
        (box.height - 2 * _padY) / (2 * leanD),
        // A rig with little on it must not blow the torso up.
        box.width * _maxTorsoShare / (2 * torsoHalfWidthOfHeight * h),
      ].reduce(math.min),
    );

    final centre = box.center;
    final tanks = <TrimBehindMark>[];
    final pieces = <TrimBehindMark>[];
    for (final p in placed) {
      final isTank = p.element.kind == TrimElementKind.tank;
      final whole = p.half ? p.kg * 2 : p.kg;
      final pieceRadius = (4 + 4 * math.sqrt(whole.abs())).clamp(5.0, 14.0);
      (isTank ? tanks : pieces).add(
        TrimBehindMark(
          elementId: p.element.id,
          kind: p.element.kind,
          centre: centre + Offset(p.lateralM * scale, -p.zM * scale),
          radius: isTank
              ? kCylinderRadiusM * scale
              : pieceRadius * (p.half ? math.sqrt1_2 : 1),
          side: p.side,
          kg: p.kg,
          half: p.half,
          draggable: p.element.spot.sided,
        ),
      );
    }
    return TrimBehindGeometry._(
      box: box,
      centre: centre,
      scale: scale,
      heightM: h,
      tiltDeg: result.rollTiltDeg,
      marks: [...tanks, ...pieces],
      fittedHeight: math.min(box.height, 2 * (leanD * scale + _padY)),
      silhouette: TrimBehindSilhouette._at(centre, scale, h),
    );
  }

  TrimBehindGeometry._({
    required this.box,
    required this.centre,
    required this.scale,
    required this.heightM,
    required this.tiltDeg,
    required this.marks,
    required this.fittedHeight,
    required this.silhouette,
  });

  /// Each piece in metres off the spine, the diver's left negative and the
  /// back up.
  static List<_Placed> _place(TrimScene scene, TrimPose pose) {
    final placed = <_Placed>[];
    for (final e in scene.elements) {
      if (e.spot == TrimSpot.floatPoint) continue;
      final isTank = e.kind == TrimElementKind.tank;
      if (!e.spot.sided && !isTank) continue;
      final z = e.spot.pointOn(scene.body, pose).z;
      final offset = e.spot.sided ? e.spot.lateralM(scene.body) : 0.0;
      final kg = e.totalSinkKg;
      // Lead and test items carried on both sides are split evenly; a piece
      // of gear logged with no side sits on the spine, as one.
      final splits =
          e.kind == TrimElementKind.lead || e.kind == TrimElementKind.test;
      if (splits && e.spot.sided && e.lateral == TrimLateral.centre) {
        placed
          ..add(_Placed(e, TrimLateral.left, -offset, z, kg / 2, half: true))
          ..add(_Placed(e, TrimLateral.right, offset, z, kg / 2, half: true));
        continue;
      }
      final sign = switch (e.lateral) {
        TrimLateral.left => -1.0,
        TrimLateral.right => 1.0,
        TrimLateral.centre => 0.0,
      };
      placed.add(
        _Placed(
          e,
          e.spot.sided ? e.lateral : TrimLateral.centre,
          e.spot.sided ? sign * offset : 0,
          z,
          kg,
          half: false,
        ),
      );
    }
    return placed;
  }

  /// A cylinder's radius: an aluminium 80 is about 18 cm across.
  static const double kCylinderRadiusM = 0.09;

  /// The torso's half width and half depth as fractions of height.
  static const double torsoHalfWidthOfHeight = 0.105;
  static const double torsoHalfDepthOfHeight = 0.065;

  /// The column at each side for the pieces' names and weights: a quarter
  /// of the width, within limits that keep both a name and the drawing
  /// readable.
  static double labelColumnOf(double width) => (width * 0.24).clamp(44, 84);

  /// The lane between a label column and the drawing, where the leaders
  /// turn toward their labels.
  static const double labelLane = 10;

  /// Room above and below the drawing for a mark's round.
  static const double _padY = 18;

  /// This layout's label column; see [labelColumnOf].
  double get labelColumn => labelColumnOf(box.width);

  /// The torso's widest share of the width.
  static const double _maxTorsoShare = 0.6;

  /// How close to the spine a drop counts as both sides, as a fraction of
  /// height (about 7 cm on a 1.75 m diver).
  static const double _bothBandOfHeight = 0.04;

  /// How far outside a mark a finger still takes it.
  static const double _hitSlop = 8;

  final Rect box;

  /// The spine, which the view leans about.
  final Offset centre;

  /// Pixels per metre.
  final double scale;
  final double heightM;

  /// Right side down positive.
  final double tiltDeg;
  final List<TrimBehindMark> marks;

  /// The height the drawing needs at this width: no more than the box.
  final double fittedHeight;

  /// The diver as a buddy behind them sees them, before the lean.
  final TrimBehindSilhouette silhouette;

  /// The silhouette's half width (to a fin's tip) and half depth (to the
  /// head and a raised fin), as fractions of height.
  static const double _silhouetteHalfWidthOfHeight = 0.19;
  static const double _silhouetteHalfDepthOfHeight = 0.13;

  /// The torso's outline before the lean.
  Rect get torso => Rect.fromCenter(
    center: centre,
    width: 2 * torsoHalfWidthOfHeight * heightM * scale,
    height: 2 * torsoHalfDepthOfHeight * heightM * scale,
  );

  /// Everything carried on the left, both-sides pieces counting half.
  double get leftKg => _total(TrimLateral.left);
  double get rightKg => _total(TrimLateral.right);

  double _total(TrimLateral side) =>
      marks.where((m) => m.side == side).fold(0.0, (sum, m) => sum + m.kg);

  /// [p] as drawn, leaned about the spine.
  Offset toScreen(Offset p) {
    final a = tiltDeg * math.pi / 180;
    final d = p - centre;
    return centre +
        Offset(
          d.dx * math.cos(a) - d.dy * math.sin(a),
          d.dx * math.sin(a) + d.dy * math.cos(a),
        );
  }

  /// [p] on screen back where it was before the lean: [toScreen] undone.
  Offset fromScreen(Offset p) {
    final a = -tiltDeg * math.pi / 180;
    final d = p - centre;
    return centre +
        Offset(
          d.dx * math.cos(a) - d.dy * math.sin(a),
          d.dx * math.sin(a) + d.dy * math.cos(a),
        );
  }

  /// The side a piece dropped at [p] goes to: the side of the spine it is
  /// on, or both sides close to the spine, read along the spine as drawn,
  /// leaning with the diver.
  TrimLateral sideAt(Offset p) {
    final dx = fromScreen(p).dx - centre.dx;
    if (dx.abs() < _bothBandOfHeight * heightM * scale) {
      return TrimLateral.centre;
    }
    return dx < 0 ? TrimLateral.left : TrimLateral.right;
  }

  /// The draggable mark under [p], drawn last first.
  TrimBehindMark? markAt(Offset p) {
    for (final m in marks.reversed) {
      if (!m.draggable) continue;
      if ((toScreen(m.centre) - p).distance <= m.radius + _hitSlop) return m;
    }
    return null;
  }
}

/// A piece placed in metres off the spine, before the scale is known.
class _Placed {
  _Placed(
    this.element,
    this.side,
    this.lateralM,
    this.zM,
    this.kg, {
    required this.half,
  });

  final TrimElement element;
  final TrimLateral side;
  final double lateralM;
  final double zM;
  final double kg;
  final bool half;
}

/// The diver from behind (issue #5028): legs bent in a frog kick, the fins
/// raised to the sides, the head beyond the shoulders. Points are drawn
/// before the lean, in the view's pixels; the back is up.
class TrimBehindSilhouette {
  TrimBehindSilhouette._({
    required this.head,
    required this.leftLeg,
    required this.rightLeg,
    required this.leftFin,
    required this.rightFin,
  });

  factory TrimBehindSilhouette._at(Offset centre, double scale, double h) {
    // Fractions of height, x to the diver's right, z toward the back.
    Offset at(double x, double z) =>
        centre + Offset(x * h * scale, -z * h * scale);
    List<Offset> leg(double sign) => [
      at(sign * 0.06, -0.03), // hip
      at(sign * 0.14, -0.07), // knee
      at(sign * 0.155, 0.03), // ankle
    ];
    List<Offset> fin(double sign) => [
      at(sign * 0.155, 0.03), // the foot pocket, at the ankle
      at(sign * 0.19, 0.12), // the blade's outer tip
      at(sign * 0.125, 0.13), // the blade's inner tip
    ];
    return TrimBehindSilhouette._(
      head: Rect.fromCircle(center: at(0, 0.085), radius: 0.045 * h * scale),
      leftLeg: leg(-1),
      rightLeg: leg(1),
      leftFin: fin(-1),
      rightFin: fin(1),
    );
  }

  final Rect head;
  final List<Offset> leftLeg;
  final List<Offset> rightLeg;
  final List<Offset> leftFin;
  final List<Offset> rightFin;

  /// Every point that bounds the silhouette.
  List<Offset> get points => [
    head.topLeft,
    head.bottomRight,
    ...leftLeg,
    ...rightLeg,
    ...leftFin,
    ...rightFin,
  ];
}
