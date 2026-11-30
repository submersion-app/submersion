import 'package:flutter/painting.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_labels.dart';

/// The rear view's labels (issue #5028): each piece named at the edge of
/// its own side, leaders that never cross.
void main() {
  const box = Rect.fromLTWH(0, 0, 320, 240);
  const pose = TrimPose.standard;

  TrimElement lead(String id, TrimSpot spot, TrimLateral side, double kg) =>
      TrimElement(
        id: id,
        label: id,
        kind: TrimElementKind.lead,
        sinkKg: kg,
        spot: spot,
        lateral: side,
      );

  TrimScene sceneOf(List<TrimElement> elements) => TrimScene(
    elements: elements,
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: 0,
    suitLiftKg: 5,
  );

  final rigScene = sceneOf([
    lead('trim-l', TrimSpot.trimPockets, TrimLateral.left, 1),
    lead('hip-l', TrimSpot.hipPockets, TrimLateral.left, 3),
    lead('waist-l', TrimSpot.waist, TrimLateral.left, 1),
    lead('thigh-l', TrimSpot.thigh, TrimLateral.left, 0.5),
    lead('trim-r', TrimSpot.trimPockets, TrimLateral.right, 1),
    lead('hip-r', TrimSpot.hipPockets, TrimLateral.right, 1),
  ]);
  final rig = TrimBehindGeometry(
    box: box,
    scene: rigScene,
    result: rigScene.trimIn(pose),
  );
  const size = Size(60, 28);
  final labels = layoutTrimBehindLabels(rig, {
    for (final m in rig.marks) m: size,
  });

  test('each piece is labelled at the edge of its own side', () {
    expect(labels, hasLength(6));
    for (final l in labels) {
      if (l.mark.side == TrimLateral.left) {
        expect(l.rect.right, lessThanOrEqualTo(box.left + rig.labelColumn));
      } else {
        expect(l.rect.left, greaterThanOrEqualTo(box.right - rig.labelColumn));
      }
    }
  });

  test('the drawing keeps clear of the label columns', () {
    for (final m in rig.marks) {
      final c = rig.toScreen(m.centre);
      expect(c.dx - m.radius, greaterThan(box.left + rig.labelColumn));
      expect(c.dx + m.radius, lessThan(box.right - rig.labelColumn));
    }
  });

  test('labels on a side stack in their marks order, apart', () {
    for (final side in [TrimLateral.left, TrimLateral.right]) {
      final mine = [
        for (final l in labels)
          if (l.mark.side == side) l,
      ]..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      final markYs = [for (final l in mine) rig.toScreen(l.mark.centre).dy];
      expect(markYs, [...markYs]..sort());
      for (var i = 1; i < mine.length; i++) {
        expect(mine[i].rect.top, greaterThanOrEqualTo(mine[i - 1].rect.bottom));
      }
    }
  });

  test('no two leaders cross', () {
    bool crosses(Offset a1, Offset a2, Offset b1, Offset b2) {
      double side(Offset p, Offset q, Offset r) =>
          (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
      return side(a1, a2, b1) * side(a1, a2, b2) < 0 &&
          side(b1, b2, a1) * side(b1, b2, a2) < 0;
    }

    List<(Offset, Offset)> segments(TrimBehindLabel l) => [
      for (var i = 1; i < l.leader.length; i++) (l.leader[i - 1], l.leader[i]),
    ];
    for (var i = 0; i < labels.length; i++) {
      for (var j = i + 1; j < labels.length; j++) {
        for (final (a1, a2) in segments(labels[i])) {
          for (final (b1, b2) in segments(labels[j])) {
            expect(crosses(a1, a2, b1, b2), isFalse);
          }
        }
      }
    }
  });

  test('the height labels need is the taller side stacked, gaps between', () {
    final sizes = {for (final m in rig.marks) m: const Size(60, 28)};
    // Four on the left, two on the right.
    expect(trimBehindLabelsHeight(sizes), 4 * 28 + 3 * trimBehindLabelGap);
    expect(trimBehindLabelsHeight(const {}), 0);
  });

  test('labels given the height they need never overlap (issue #5249)', () {
    const tall = Size(60, 46);
    final sizes = {for (final m in rig.marks) m: tall};
    final needed = trimBehindLabelsHeight(sizes);
    expect(needed, greaterThan(box.height / 2));
    final g = TrimBehindGeometry(
      box: Rect.fromLTWH(0, 0, box.width, needed),
      scene: rigScene,
      result: rigScene.trimIn(pose),
    );
    final placed = layoutTrimBehindLabels(g, {
      for (final m in g.marks) m: tall,
    });
    for (final l in placed) {
      expect(l.rect.top, greaterThanOrEqualTo(g.box.top));
      expect(l.rect.bottom, lessThanOrEqualTo(g.box.bottom + 1e-9));
    }
    for (var i = 0; i < placed.length; i++) {
      for (var j = i + 1; j < placed.length; j++) {
        expect(
          placed[i].rect.overlaps(placed[j].rect),
          isFalse,
          reason: '${placed[i].mark.elementId} ${placed[j].mark.elementId}',
        );
      }
    }
  });

  test('the level line runs between the label columns, not through them', () {
    final (from, to) = rig.levelLine;
    expect(from.dy, rig.centre.dy);
    expect(to.dy, rig.centre.dy);
    for (final l in labels) {
      final x0 = l.rect.left;
      final x1 = l.rect.right;
      expect(x1 <= from.dx || x0 >= to.dx, isTrue, reason: l.mark.elementId);
    }
  });

  test('a label is laid out within its column, at most three lines', () {
    final p = trimBehindLabelPainter(
      text: 'A very long piece name that wraps\n1.0 kg',
      style: const TextStyle(fontSize: 11),
      side: TrimLateral.left,
      column: 60,
    );
    addTearDown(p.dispose);
    expect(p.width, lessThanOrEqualTo(60));
    expect(p.computeLineMetrics().length, lessThanOrEqualTo(3));
    expect(p.textAlign, TextAlign.right);
  });
}
