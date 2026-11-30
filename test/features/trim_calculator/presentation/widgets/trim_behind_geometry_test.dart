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
  const pose = TrimPose.standard;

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

  TrimBehindGeometry layout(List<TrimElement> elements) {
    final scene = TrimScene(
      elements: elements,
      modelNetKg: -1,
      liftSpot: TrimSpot.wing,
      body: TrimBody(heightCm: 175, bodyMassKg: 80),
      timestamp: 0,
      suitLiftKg: 5,
    );
    return TrimBehindGeometry(
      box: box,
      scene: scene,
      result: scene.trimIn(pose),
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
    // each edge.
    final drawing =
        box.width - 2 * (g.labelColumn + TrimBehindGeometry.labelLane);
    expect(r.centre.dx - l.centre.dx, greaterThan(drawing * 0.4));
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

  test('the rear silhouette: fins out to the sides, the head beyond', () {
    final g = layout(const []);
    final s = g.silhouette;
    expect(s.leftFin.first.dx, lessThan(g.torso.left));
    expect(s.rightFin.first.dx, greaterThan(g.torso.right));
    expect(s.head.center.dy, lessThan(g.centre.dy));
    for (final p in s.points) {
      expect(box.inflate(1).contains(g.toScreen(p)), isTrue, reason: '$p');
    }
  });
}
