import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/core/buoyancy/trim/trim_body.dart';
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
/// lean and every pose, so it never changes as pieces change sides or the
/// diver is posed. Given a [drawingHeight] below the box's, the drawing is
/// fitted to that and centred in the taller box, which leaves room for a
/// long column of labels.
class TrimBehindGeometry {
  factory TrimBehindGeometry({
    required Rect box,
    required TrimScene scene,
    required TrimResult result,
    TrimPose pose = TrimPose.standard,
    double? drawingHeight,
  }) {
    final body = scene.body;
    final h = body.heightM;
    final placed = _place(scene, pose);

    // Everything the drawing must hold, in metres off the spine (x to the
    // diver's right, z toward the back): the diver in every pose the
    // sliders allow, so the scale holds still while the diver is posed,
    // and each piece (a cylinder's whole round).
    final reach = <Offset>[
      ...TrimBehindSilhouette._envelope(body),
      for (final p in placed)
        if (p.element.kind == TrimElementKind.tank) ...[
          Offset(p.lateralM - kCylinderRadiusM, p.zM),
          Offset(p.lateralM + kCylinderRadiusM, p.zM),
          Offset(p.lateralM, p.zM - kCylinderRadiusM),
          Offset(p.lateralM, p.zM + kCylinderRadiusM),
        ] else
          Offset(p.lateralM, p.zM),
    ];

    // How far it reaches out to a side, up and down, at any lean up to the
    // largest, so the scale never changes as pieces change sides.
    var halfW = 0.0;
    var up = 0.0;
    var down = 0.0;
    for (var i = -_leanSteps; i <= _leanSteps; i++) {
      final a = i / _leanSteps * kMaxRollTiltDeg * math.pi / 180;
      final c = math.cos(a);
      final s = math.sin(a);
      for (final q in reach) {
        // On screen the back is up: y is -z.
        final x = q.dx * c + q.dy * s;
        final y = q.dx * s - q.dy * c;
        halfW = math.max(halfW, x.abs());
        up = math.max(up, -y);
        down = math.max(down, y);
      }
    }

    final tall = math.min(box.height, drawingHeight ?? box.height);
    final scale = math.max(
      0.0,
      [
        (box.width - 2 * (labelColumnOf(box.width) + labelLane)) / (2 * halfW),
        (tall - 2 * _padY) / (up + down),
        // A rig with little on it must not blow the torso up.
        box.width * _maxTorsoShare / (2 * torsoHalfWidthOfHeight * h),
      ].reduce(math.min),
    );

    // The spine sits where the drawing, taller below (hanging arms) than
    // above (raised fins), is centred in the box.
    final centre = box.center + Offset(0, (up - down) * scale / 2);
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
      fittedHeight: math.min(box.height, (up + down) * scale + 2 * _padY),
      silhouette: TrimBehindSilhouette._at(centre, scale, body, pose),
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
      // of gear logged with no side sits on the spine, as one, unless it is
      // carried on a limb, where it is counted half on each (the arms and
      // legs are drawn off the spine, so there is nothing there to hold it).
      final splits =
          e.kind == TrimElementKind.lead ||
          e.kind == TrimElementKind.test ||
          e.spot.segment != TrimSegment.torso;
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

  /// The leans, each way, the drawing is fitted at: enough that the reach
  /// found between them is within a pixel or two of the true one.
  static const int _leanSteps = 8;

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

  /// The level line through the spine, across the drawing between the
  /// label columns, so it never runs through a name.
  (Offset, Offset) get levelLine => (
    Offset(box.left + labelColumn, centre.dy),
    Offset(box.right - labelColumn, centre.dy),
  );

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

/// The diver from behind (issues #5028, #5249): the head beyond the
/// shoulders, the arms and legs posed as the side view poses them, and the
/// fins flat at the ankles. Points are drawn before the lean, in the view's
/// pixels; the back is up.
///
/// Seen from the fins, a limb's run along the body points at the viewer, so
/// only its height off the spine shows: hands hanging under the chest show
/// a whole arm below the torso, while arms at the sides or reaching ahead
/// show end on at the shoulder; the shins rise behind as the knees bend.
/// Each limb sits as far off the spine as the pieces carried on it.
class TrimBehindSilhouette {
  TrimBehindSilhouette._({
    required this.head,
    required this.leftArm,
    required this.rightArm,
    required this.leftLeg,
    required this.rightLeg,
    required this.leftFin,
    required this.rightFin,
    required this.armWidth,
    required this.legWidth,
  });

  factory TrimBehindSilhouette._at(
    Offset centre,
    double scale,
    TrimBody body,
    TrimPose pose,
  ) {
    final m = _Limbs(body, pose);
    Offset at(Offset metres) =>
        centre + Offset(metres.dx * scale, -metres.dy * scale);
    List<Offset> all(List<Offset> metres) => [for (final p in metres) at(p)];
    return TrimBehindSilhouette._(
      head: Rect.fromCircle(
        center: at(m.headCentre),
        radius: m.headRadius * scale,
      ),
      leftArm: all(m.arm(-1)),
      rightArm: all(m.arm(1)),
      leftLeg: all(m.leg(-1)),
      rightLeg: all(m.leg(1)),
      leftFin: all(m.fin(-1)),
      rightFin: all(m.fin(1)),
      armWidth: m.armWidth * scale,
      legWidth: m.legWidth * scale,
    );
  }

  /// Every point, in metres off the spine, the diver reaches in any pose
  /// the sliders allow, limb widths included: arms hanging straight down
  /// and lying along the body, legs fully bent and straight.
  static List<Offset> _envelope(TrimBody body) {
    final points = <Offset>[];
    for (final pose in [
      TrimPose(armReach: 0.5, kneeBendDeg: 90),
      TrimPose(armReach: 0, kneeBendDeg: 0),
    ]) {
      final m = _Limbs(body, pose);
      points
        ..add(m.headCentre + Offset(0, m.headRadius))
        ..add(m.headCentre - Offset(0, m.headRadius));
      for (final sign in const [-1.0, 1.0]) {
        for (final (limb, width) in [
          (m.arm(sign), m.armWidth),
          (m.leg(sign), m.legWidth),
        ]) {
          final r = width / 2;
          for (final p in limb) {
            points.addAll([
              p + Offset(r, 0),
              p - Offset(r, 0),
              p + Offset(0, r),
              p - Offset(0, r),
            ]);
          }
        }
        points.addAll(m.fin(sign));
      }
    }
    return points;
  }

  final Rect head;

  /// Shoulder to hand.
  final List<Offset> leftArm;
  final List<Offset> rightArm;

  /// Knee to ankle: the thigh runs straight at the viewer, so it shows only
  /// as the knee's round.
  final List<Offset> leftLeg;
  final List<Offset> rightLeg;

  /// The blade's outline, flat at the ankle.
  final List<Offset> leftFin;
  final List<Offset> rightFin;

  /// How thick an arm and a leg are drawn.
  final double armWidth;
  final double legWidth;

  /// Every point that bounds the silhouette.
  List<Offset> get points => [
    head.topLeft,
    head.bottomRight,
    ...leftArm,
    ...rightArm,
    ...leftLeg,
    ...rightLeg,
    ...leftFin,
    ...rightFin,
  ];
}

/// The rear diver's parts in metres off the spine for one pose: x to the
/// diver's right, z toward the back.
class _Limbs {
  _Limbs(this.body, this.pose);

  final TrimBody body;
  final TrimPose pose;

  double get _h => body.heightM;

  Offset get headCentre => Offset(0, 0.085 * _h);
  double get headRadius => 0.045 * _h;

  /// An upper arm is about 8 cm across, a calf about 10 cm.
  double get armWidth => 0.045 * _h;
  double get legWidth => 0.06 * _h;

  /// The shoulder to the middle of the hand, as far off the spine as a
  /// piece in the hand sits.
  List<Offset> arm(double sign) {
    final x = sign * TrimSpot.hand.lateralM(body);
    return [Offset(x, body.shoulder.z), Offset(x, body.hand(pose).z)];
  }

  /// The knee, as far off the spine as a calf weight, to the ankle, where
  /// an ankle weight sits.
  List<Offset> leg(double sign) => [
    Offset(sign * TrimSpot.calf.lateralM(body), body.knee.z),
    Offset(sign * TrimSpot.ankles.lateralM(body), body.ankle(pose).z),
  ];

  /// The blade, held flat behind the foot whatever the knee bend, seen
  /// along its length: a thin band at the ankle, turned out a little.
  List<Offset> fin(double sign) {
    final ankle = leg(sign).last;
    final inner = ankle.dx - sign * 0.03 * _h;
    final outer = ankle.dx + sign * 0.065 * _h;
    final t = 0.012 * _h;
    return [
      Offset(inner, ankle.dy + t),
      Offset(outer, ankle.dy + t * 1.6),
      Offset(outer, ankle.dy - t * 0.6),
      Offset(inner, ankle.dy - t),
    ];
  }
}
