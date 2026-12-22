import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';

/// The behind view's layout (issue #5028): the diver seen from the fins,
/// back up, each piece that can roll them at its side, leaning with roll.
void main() {
  const box = Rect.fromLTWH(0, 0, 200, 160);

  TrimElement el(
    String id,
    double kg,
    TrimSpot spot, {
    TrimLateral lateral = TrimLateral.centre,
    TrimElementKind kind = TrimElementKind.lead,
  }) => TrimElement(
    id: id,
    label: id,
    kind: kind,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
  );

  TrimBehindGeometry layout(
    List<TrimElement> elements, {
    TrimPose pose = TrimPose.standard,
    Rect? within,
    double? drawingHeight,
  }) {
    final scene = TrimScene(
      elements: elements,
      modelNetKg: -1,
      liftSpot: TrimSpot.wing,
      body: TrimBody(heightCm: 175, bodyMassKg: 80),
      timestamp: 0,
      suitLiftKg: 5,
    );
    return TrimBehindGeometry(
      box: within ?? box,
      scene: scene,
      result: scene.trimIn(pose),
      pose: pose,
      drawingHeight: drawingHeight,
    );
  }

  TrimBehindMark mark(TrimBehindGeometry g, String id) =>
      g.marks.singleWhere((m) => m.elementId == id);

  test('a left piece is drawn left of the spine, a right one right', () {
    final g = layout([
      el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
      el('r', 3, TrimSpot.hipPockets, lateral: TrimLateral.right),
    ]);
    expect(mark(g, 'l').centre.dx, lessThan(g.centre.dx));
    expect(mark(g, 'r').centre.dx, greaterThan(g.centre.dx));
    expect(mark(g, 'l').side, TrimLateral.left);
    expect(
      mark(g, 'l').centre.dx - g.centre.dx,
      closeTo(-(mark(g, 'r').centre.dx - g.centre.dx), 1e-9),
    );
  });

  test('a piece carried on both sides is drawn as two halves', () {
    final g = layout([el('belt', 4, TrimSpot.waist)]);
    final halves = g.marks.where((m) => m.elementId == 'belt').toList();
    expect(halves, hasLength(2));
    expect(halves.map((m) => m.kg), [2, 2]);
    expect(halves.every((m) => m.half), isTrue);
    expect(halves.map((m) => m.side).toSet(), {
      TrimLateral.left,
      TrimLateral.right,
    });
  });

  test(
    'the back is up: a back cylinder above the spine, a chest clip below',
    () {
      final g = layout([
        el('tank', -1.4, TrimSpot.backTank, kind: TrimElementKind.tank),
        el('clip', 1, TrimSpot.stageClip, lateral: TrimLateral.left),
      ]);
      expect(mark(g, 'tank').centre.dy, lessThan(g.centre.dy));
      expect(mark(g, 'tank').centre.dx, closeTo(g.centre.dx, 1e-9));
      expect(mark(g, 'clip').centre.dy, greaterThan(g.centre.dy));
    },
  );

  test('centred gear that cannot roll the diver is left out', () {
    final g = layout([el('plate', 2, TrimSpot.backplate)]);
    expect(g.marks, isEmpty);
  });

  test('only pieces on a sided spot can be dragged across', () {
    final g = layout([
      el('tank', -1.4, TrimSpot.backTank, kind: TrimElementKind.tank),
      el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    expect(mark(g, 'tank').draggable, isFalse);
    expect(mark(g, 'l').draggable, isTrue);
  });

  test('left and right totals count what each side carries', () {
    final g = layout([
      el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
      el('t', 1, TrimSpot.trimPockets, lateral: TrimLateral.left),
      el('r', 1, TrimSpot.hipPockets, lateral: TrimLateral.right),
      el('belt', 2, TrimSpot.waist),
    ]);
    expect(g.leftKg, 5);
    expect(g.rightKg, 2);
  });

  test('a diver rolling left leans left: the left side drops', () {
    final g = layout([
      el('l', 4, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    expect(g.tiltDeg, lessThan(0));
    final l = mark(g, 'l');
    expect(g.toScreen(l.centre).dy, greaterThan(l.centre.dy));
  });

  test('a level diver does not lean', () {
    final g = layout([
      el('l', 2, TrimSpot.hipPockets, lateral: TrimLateral.left),
      el('r', 2, TrimSpot.hipPockets, lateral: TrimLateral.right),
    ]);
    expect(g.tiltDeg, 0);
  });

  test(
    'a drop lands on the side of the spine it is on, both in the middle',
    () {
      final g = layout(const []);
      expect(g.sideAt(Offset(box.left + 4, g.centre.dy)), TrimLateral.left);
      expect(g.sideAt(Offset(box.right - 4, g.centre.dy)), TrimLateral.right);
      expect(g.sideAt(g.centre), TrimLateral.centre);
    },
  );

  test('a drop on a leaning diver is read along the leaning spine', () {
    final g = layout([
      el('l', 6, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    expect(g.tiltDeg, lessThan(-10));
    // Far up the leaning spine the drawn spine sits well off the upright
    // one; a drop on it is still the spine.
    final up = g.toScreen(g.centre + Offset(0, -box.height));
    expect((up.dx - g.centre.dx).abs(), greaterThan(40));
    expect(g.sideAt(up), TrimLateral.centre);
    final down = g.toScreen(g.centre + Offset(0, box.height));
    expect(g.sideAt(down), TrimLateral.centre);
    // And each side of it is that side, as drawn.
    final left = g.toScreen(g.centre + Offset(-box.width / 3, -box.height));
    expect(g.sideAt(left), TrimLateral.left);
    final right = g.toScreen(g.centre + Offset(box.width / 3, box.height));
    expect(g.sideAt(right), TrimLateral.right);
  });

  test('a sidemount rig fits inside the box', () {
    final g = layout([
      el(
        'sm',
        -1,
        TrimSpot.sidemount,
        lateral: TrimLateral.left,
        kind: TrimElementKind.tank,
      ),
      el(
        'sm2',
        -1,
        TrimSpot.sidemount,
        lateral: TrimLateral.right,
        kind: TrimElementKind.tank,
      ),
      el('l', 6, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    for (final m in g.marks) {
      final c = g.toScreen(m.centre);
      expect(box.inflate(1).contains(c - Offset(m.radius, 0)), isTrue);
      expect(box.inflate(1).contains(c + Offset(m.radius, 0)), isTrue);
    }
  });

  test('a pocket rig spreads across the width it is given', () {
    final g = layout([
      el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
      el('r', 1, TrimSpot.hipPockets, lateral: TrimLateral.right),
    ]);
    final l = g.marks.firstWhere((m) => m.elementId == 'l');
    final r = g.marks.firstWhere((m) => m.elementId == 'r');
    // The drawing's own width: the box less a label column and its lane at
    // each edge. The diver's hanging arms, which swing out as they lean,
    // take some of it (issue #5249).
    final drawing =
        box.width - 2 * (g.labelColumn + TrimBehindGeometry.labelLane);
    expect(r.centre.dx - l.centre.dx, greaterThan(drawing * 0.35));
  });

  test('it asks for only the height its drawing needs', () {
    final g = layout([
      el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    expect(g.fittedHeight, lessThan(box.height));
    expect(g.fittedHeight, greaterThan(0));
  });

  test('its scale does not change as a piece changes sides', () {
    final left = layout([
      el('l', 4, TrimSpot.hipPockets, lateral: TrimLateral.left),
    ]);
    final both = layout([el('l', 4, TrimSpot.hipPockets)]);
    expect(left.scale, both.scale);
  });

  test('gear with no side is drawn once, on the spine', () {
    final g = layout([
      el('light', 0.5, TrimSpot.hipPockets, kind: TrimElementKind.gear),
    ]);
    final marks = g.marks.where((m) => m.elementId == 'light').toList();
    expect(marks, hasLength(1));
    expect(marks.single.half, isFalse);
    expect(marks.single.centre.dx, closeTo(g.centre.dx, 1e-9));
    expect(marks.single.draggable, isTrue);
  });

  test('gear with no side in the hand is drawn half in each hand', () {
    final g = layout([
      el('light', 1, TrimSpot.hand, kind: TrimElementKind.gear),
    ]);
    final halves = g.marks.where((m) => m.elementId == 'light').toList();
    expect(halves, hasLength(2));
    expect(halves.every((m) => m.half), isTrue);
    expect(halves.map((m) => m.kg), [0.5, 0.5]);
    final s = g.silhouette;
    final left = halves.singleWhere((m) => m.side == TrimLateral.left);
    final right = halves.singleWhere((m) => m.side == TrimLateral.right);
    expect(left.centre.dx, closeTo(s.leftArm.last.dx, 1e-6));
    expect(left.centre.dy, closeTo(s.leftArm.last.dy, 1e-6));
    expect(right.centre.dx, closeTo(s.rightArm.last.dx, 1e-6));
  });

  test('the rear silhouette: the head beyond, the fins at the ankles', () {
    final g = layout(const []);
    final s = g.silhouette;
    expect(s.head.center.dy, lessThan(g.centre.dy));
    expect(s.leftFin.first.dx, lessThan(g.centre.dx));
    expect(s.rightFin.first.dx, greaterThan(g.centre.dx));
    for (final (fin, leg) in [
      (s.leftFin, s.leftLeg),
      (s.rightFin, s.rightLeg),
    ]) {
      final top = fin.map((p) => p.dy).reduce((a, b) => a < b ? a : b);
      final bottom = fin.map((p) => p.dy).reduce((a, b) => a > b ? a : b);
      expect(leg.last.dy, inInclusiveRange(top, bottom));
    }
  });

  group('the limbs follow the pose (issue #5249)', () {
    TrimPose posed({double reach = 0.5, double bend = 90}) =>
        TrimPose(armReach: reach, kneeBendDeg: bend);

    test('it has an arm at each side, from the shoulder', () {
      final s = layout(const []).silhouette;
      expect(s.leftArm, hasLength(2));
      expect(s.leftArm.first.dx, lessThan(s.rightArm.first.dx));
      expect(s.armWidth, greaterThan(0));
    });

    test('hands hanging under the chest show below the torso', () {
      final g = layout(const [], pose: posed(reach: 0.5));
      expect(g.silhouette.leftArm.last.dy, greaterThan(g.torso.bottom));
      expect(g.silhouette.rightArm.last.dy, greaterThan(g.torso.bottom));
    });

    test('arms at the sides or reaching ahead end level with the shoulder', () {
      for (final reach in [0.0, 1.0]) {
        final g = layout(const [], pose: posed(reach: reach));
        final arm = g.silhouette.leftArm;
        expect(arm.last.dy, closeTo(arm.first.dy, 1e-6), reason: '$reach');
        expect(arm.last.dy, inInclusiveRange(g.torso.top, g.torso.bottom));
      }
    });

    test('the arms rise as they reach further from straight down', () {
      final down = layout(const [], pose: posed(reach: 0.5));
      final part = layout(const [], pose: posed(reach: 0.8));
      expect(
        part.silhouette.leftArm.last.dy,
        lessThan(down.silhouette.leftArm.last.dy),
      );
    });

    test('bent knees raise the shins and fins above the back', () {
      final g = layout(const [], pose: posed(bend: 90));
      expect(g.silhouette.leftLeg.last.dy, lessThan(g.torso.top));
      expect(g.silhouette.rightLeg.last.dy, lessThan(g.torso.top));
    });

    test('straight legs keep the ankles level with the knees', () {
      final g = layout(const [], pose: posed(bend: 0));
      final leg = g.silhouette.leftLeg;
      expect(leg.last.dy, closeTo(leg.first.dy, 1e-6));
    });

    test('a piece in the hand rides the hand, ankle weights the ankle', () {
      for (final p in [
        posed(reach: 0.5, bend: 90),
        posed(reach: 0.2, bend: 30),
      ]) {
        final g = layout([
          el('light', 1, TrimSpot.hand, lateral: TrimLateral.left),
          el('ankle', 0.5, TrimSpot.ankles, lateral: TrimLateral.right),
        ], pose: p);
        final s = g.silhouette;
        final light = mark(g, 'light').centre;
        final ankle = mark(g, 'ankle').centre;
        expect(light.dx, closeTo(s.leftArm.last.dx, 1e-6));
        expect(light.dy, closeTo(s.leftArm.last.dy, 1e-6));
        // Ankle weights sit just above the ankle, on the shin.
        final knee = s.rightLeg.first;
        final foot = s.rightLeg.last;
        expect(ankle.dx, closeTo(foot.dx, 1e-6));
        expect(
          ankle.dy,
          inInclusiveRange(
            foot.dy < knee.dy ? foot.dy : knee.dy,
            foot.dy < knee.dy ? knee.dy : foot.dy,
          ),
        );
        expect((ankle - foot).distance, lessThan(s.legWidth / 2));
      }
    });

    test('its scale and place hold still as the diver poses', () {
      final elements = [
        el('light', 1, TrimSpot.hand, lateral: TrimLateral.left),
        el('l', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
      ];
      final standard = layout(elements);
      for (final p in [
        posed(reach: 0, bend: 0),
        posed(reach: 1, bend: 45),
        posed(reach: 0.3, bend: 90),
      ]) {
        final g = layout(elements, pose: p);
        expect(g.scale, standard.scale);
        expect(g.centre, standard.centre);
      }
    });

    test('every pose fits inside the box, leaning as far as it can', () {
      for (final p in [
        posed(reach: 0.5, bend: 90),
        posed(reach: 0, bend: 0),
        posed(reach: 1, bend: 60),
      ]) {
        final g = layout([
          el('l', 8, TrimSpot.hipPockets, lateral: TrimLateral.left),
        ], pose: p);
        for (final q in g.silhouette.points) {
          expect(
            box.inflate(1).contains(g.toScreen(q)),
            isTrue,
            reason: '$p $q',
          );
        }
      }
    });
  });

  test('a taller box with a drawing height keeps the drawing its size', () {
    final fitted = layout(const []);
    final tall = layout(
      const [],
      within: Rect.fromLTWH(0, 0, box.width, fitted.fittedHeight + 120),
      drawingHeight: fitted.fittedHeight,
    );
    expect(tall.scale, closeTo(fitted.scale, 1e-9));
    expect(tall.fittedHeight, closeTo(fitted.fittedHeight, 1e-9));
  });
}
