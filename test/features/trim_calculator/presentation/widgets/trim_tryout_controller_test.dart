import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_placement.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/domain/trim_fixes.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

/// The try-out sheet's state (issue #5028): moves, sides, test items, pose
/// and time, none of it saved.
void main() {
  TrimScene sceneAt(int? t) => TrimScene(
    elements: [
      const TrimElement(
        id: 'lead',
        label: 'Belt',
        kind: TrimElementKind.lead,
        sinkKg: 6,
        spot: TrimSpot.waist,
        pieceIds: ['weights_belt_side'],
      ),
      const TrimElement(
        id: 'suit',
        label: 'Suit',
        kind: TrimElementKind.gear,
        sinkKg: 0,
        spot: TrimSpot.floatPoint,
      ),
      const TrimElement(
        id: 'gear-lead:bp',
        label: 'Weighted backplate',
        kind: TrimElementKind.lead,
        sinkKg: 1,
        spot: TrimSpot.backplate,
        itemId: 'bp',
      ),
      const TrimElement(
        id: 'light',
        label: 'Light',
        kind: TrimElementKind.gear,
        sinkKg: 0.5,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.left,
        movableTo: [TrimSpot.hipPockets, TrimSpot.chestClip],
      ),
      TrimElement(
        id: 'tank',
        label: 'AL80',
        kind: TrimElementKind.tank,
        sinkKg: (t ?? 60) == 0 ? 1.0 : -1.0,
        spot: TrimSpot.backTank,
        valveSinkKg: 0.7,
      ),
    ],
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: t ?? 60,
  );

  TrimTryoutController controller() =>
      TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 60);

  TrimElement el(TrimTryoutController c, String id) =>
      c.scene.elements.singleWhere((e) => e.id == id);

  test('moving lead to the trim pockets changes pitch', () {
    final c = controller();
    final before = c.result.pitchKgM;
    c.move('lead', TrimSpot.trimPockets);
    expect(el(c, 'lead').spot, TrimSpot.trimPockets);
    expect(c.result.pitchKgM, lessThan(before));
  });

  test('a moved element drops its drawing and keeps its chip', () {
    final c = controller()..move('lead', TrimSpot.trimPockets);
    expect(el(c, 'lead').pieceIds, isEmpty);
  });

  test('only lead and test items move between spots', () {
    final c = controller()..addTestItem('Canister', 2);
    final test = c.scene.elements.singleWhere(
      (e) => e.kind == TrimElementKind.test,
    );
    expect(c.canMove(el(c, 'lead')), isTrue);
    expect(c.canMove(test), isTrue);
    expect(c.canMove(el(c, 'suit')), isFalse);
    expect(c.canMove(el(c, 'tank')), isFalse);
    expect(c.canMove(el(c, 'light')), isFalse);
    expect(c.spotsFor(el(c, 'lead')), isNot(contains(TrimSpot.floatPoint)));
  });

  test('gear and cylinders stay on the spot the dive had them on', () {
    final c = controller()
      ..move('tank', TrimSpot.sidemount)
      ..move('light', TrimSpot.chestClip);
    expect(el(c, 'tank').spot, TrimSpot.backTank);
    expect(el(c, 'light').spot, TrimSpot.hipPockets);
  });

  test('gear on a sided spot swaps sides, and is never split', () {
    final c = controller()..cycleSide('light');
    expect(el(c, 'light').lateral, TrimLateral.right);
    c.cycleSide('light');
    expect(el(c, 'light').lateral, TrimLateral.left);
    c.setSide('light', TrimLateral.centre);
    expect(el(c, 'light').lateral, TrimLateral.left);
    c.setSide('light', TrimLateral.right);
    expect(el(c, 'light').lateral, TrimLateral.right);
  });

  test('only lead and test items can be split across both sides', () {
    final c = controller();
    expect(c.canSplit(el(c, 'lead')), isTrue);
    expect(c.canSplit(el(c, 'light')), isFalse);
    expect(c.canSplit(el(c, 'tank')), isFalse);
  });

  test('tapping cycles both, left, right on a sided spot', () {
    final c = controller()..move('lead', TrimSpot.hipPockets);
    c.cycleSide('lead');
    expect(el(c, 'lead').lateral, TrimLateral.left);
    c.cycleSide('lead');
    expect(el(c, 'lead').lateral, TrimLateral.right);
    c.cycleSide('lead');
    expect(el(c, 'lead').lateral, TrimLateral.centre);
  });

  test('a centred spot ignores a side change', () {
    final c = controller()
      ..move('lead', TrimSpot.backplate)
      ..cycleSide('lead');
    expect(el(c, 'lead').lateral, TrimLateral.centre);
  });

  test('a test item is added at the waist and weighs in', () {
    final c = controller();
    final before = c.result.balancingLiftKg;
    c.addTestItem('Canister', 1.5);
    final item = c.scene.elements.last;
    expect(item.kind, TrimElementKind.test);
    expect(item.spot, TrimSpot.waist);
    expect(item.label, 'Canister');
    expect(c.result.balancingLiftKg, before + 1.5);
  });

  test('the time changes the tanks and keeps every move', () {
    final c = controller()..move('lead', TrimSpot.trimPockets);
    c.setTimestamp(0);
    expect(el(c, 'tank').sinkKg, 1.0);
    expect(el(c, 'lead').spot, TrimSpot.trimPockets);
  });

  test('pose changes pitch', () {
    final c = controller();
    final bent = c.result.pitchKgM;
    c.setPose(TrimPose(armReach: 0.5, kneeBendDeg: 0));
    expect(c.result.pitchKgM, isNot(bent));
  });

  test('reset restores the scene, the standard pose and the opening time', () {
    final c = controller()
      ..move('lead', TrimSpot.trimPockets)
      ..addTestItem('x', 1)
      ..setPose(TrimPose(armReach: 1, kneeBendDeg: 0))
      ..setTimestamp(0);
    c.reset();
    expect(el(c, 'lead').spot, TrimSpot.waist);
    expect(c.scene.elements.length, sceneAt(null).elements.length);
    expect(c.pose, TrimPose.standard);
    expect(c.timestamp, 60);
  });

  test('every change notifies', () {
    final c = controller();
    var n = 0;
    c.addListener(() => n++);
    c
      ..move('lead', TrimSpot.trimPockets)
      ..cycleSide('lead')
      ..addTestItem('x', 1)
      ..setPose(TrimPose.standard)
      ..setTimestamp(0)
      ..reset();
    expect(n, 6);
  });

  group('tank height (research C)', () {
    test('slides a back-mounted tank along the band, and only the tank', () {
      final c = controller();
      final before = c.result.pitchKgM;
      c.setTankShift(-0.05);
      expect(el(c, 'tank').shiftM, -0.05);
      expect(el(c, 'lead').shiftM, 0);
      expect(c.tankShiftM, -0.05);
      expect(c.result.pitchKgM, isNot(closeTo(before, 1e-9)));
    });

    test('stays within 10 cm either way', () {
      final c = controller()..setTankShift(0.5);
      expect(c.tankShiftM, kTrimTankShiftMaxM);
      c.setTankShift(-0.5);
      expect(c.tankShiftM, -kTrimTankShiftMaxM);
    });

    test('there is a back tank to slide as logged', () {
      expect(controller().hasBackTank, isTrue);
    });

    test('Reset puts the tank back', () {
      final c = controller()
        ..setTankShift(0.08)
        ..reset();
      expect(c.tankShiftM, 0);
      expect(el(c, 'tank').shiftM, 0);
    });
  });

  test('fixes are worked out once per scene and pose', () {
    final c = controller();
    final first = c.fixes(0.5);
    expect(identical(c.fixes(0.5), first), isTrue);
    c.move('lead', TrimSpot.trimPockets);
    expect(identical(c.fixes(0.5), first), isFalse);
  });

  group('lead rows', () {
    test('start as the logged weights, not the built-in ballast', () {
      final c = controller();
      expect(c.leadRows.map((r) => r.id), ['lead']);
      expect(c.leadRows.single.kg, 6);
      expect(c.leadTotalKg, 6);
      expect(c.canMove(el(c, 'gear-lead:bp')), isFalse);
      expect(c.canSplit(el(c, 'gear-lead:bp')), isFalse);
    });

    test('seed rows replace the logged lead', () {
      final c = TrimTryoutController(
        sceneAt: sceneAt,
        openingTimestamp: 60,
        seedLeadRows: const [
          TrimLeadRow(
            id: 'seed',
            label: '',
            kg: 4,
            spot: TrimSpot.hipPockets,
            lateral: TrimLateral.left,
          ),
        ],
        modelLeadKg: 4,
      );
      expect(c.leadRows.map((r) => r.id), ['seed']);
      expect(c.scene.elements.where((e) => e.id == 'lead'), isEmpty);
      expect(el(c, 'seed').lateral, TrimLateral.left);
    });

    test('adding 1 kg makes the diver 1 kg heavier', () {
      final c = controller();
      final before = c.scene.modelNetKg;
      c.setLeadKg('lead', 7);
      expect(c.scene.modelNetKg, closeTo(before - 1, 1e-9));
      expect(c.leadTotalKg, 7);
    });

    test('every row at 0 still gives a verdict', () {
      final c = controller()..setLeadKg('lead', 0);
      expect(c.result.pitchKgM.isFinite, isTrue);
      expect(c.result.rollKgM.isFinite, isTrue);
    });

    test('a row cannot go below 0', () {
      final c = controller()..setLeadKg('lead', -2);
      expect(c.leadRows.single.kg, 0);
    });

    test('moving a row to an unsided spot centres it', () {
      final c = controller()
        ..setLeadSpot('lead', TrimSpot.hipPockets)
        ..setLeadSide('lead', TrimLateral.right)
        ..setLeadSpot('lead', TrimSpot.backplate);
      expect(c.leadRows.single.lateral, TrimLateral.centre);
    });

    test("dragging a row's chip moves the row", () {
      final c = controller()..move('lead', TrimSpot.trimPockets);
      expect(c.leadRows.single.spot, TrimSpot.trimPockets);
    });

    test('a row can be added and removed', () {
      final c = controller();
      final id = c.addLeadRow();
      expect(c.leadRows, hasLength(2));
      expect(c.leadRows.last.kg, 0);
      expect(c.leadRows.last.spot, TrimSpot.hipPockets);
      c.removeLeadRow(id);
      expect(c.leadRows, hasLength(1));
    });

    test('built-in ballast swaps sides only', () {
      final c = controller()..move('gear-lead:bp', TrimSpot.hipPockets);
      expect(el(c, 'gear-lead:bp').spot, TrimSpot.backplate);
    });

    test('reset restores the rows', () {
      final c = controller()
        ..setLeadKg('lead', 9)
        ..addLeadRow()
        ..reset();
      expect(c.leadRows.map((r) => r.kg), [6]);
    });

    test('a test item can be removed', () {
      final c = controller()..addTestItem('Canister', 2);
      final test = c.scene.elements.singleWhere(
        (e) => e.kind == TrimElementKind.test,
      );
      c.removeTestItem(test.id);
      expect(
        c.scene.elements.where((e) => e.kind == TrimElementKind.test),
        isEmpty,
      );
    });
  });

  test('rebasing on a changed rig keeps the rows and the edits', () {
    final c = controller()
      ..setLeadKg('lead', 8)
      ..setPose(TrimPose.standard.copyWith(armReach: 0));
    TrimScene heavier(int? t) => sceneAt(t).copyWith(modelNetKg: -3);
    c.rebase(heavier, modelLeadKg: 6);
    expect(c.leadRows.single.kg, 8);
    expect(c.pose.armReach, 0);
    expect(c.scene.modelNetKg, closeTo(-3 - 2, 1e-9));
  });

  group('applying a fix (issue #5249)', () {
    final body = TrimBody(heightCm: 175, bodyMassKg: 80);
    TrimElement lead(
      String id,
      double kg,
      TrimSpot spot, {
      TrimLateral lateral = TrimLateral.centre,
    }) => TrimElement(
      id: id,
      label: id,
      kind: TrimElementKind.lead,
      sinkKg: kg,
      spot: spot,
      lateral: lateral,
    );
    const fins = TrimElement(
      id: 'fins',
      label: 'Fins',
      kind: TrimElementKind.gear,
      sinkKg: kVentedFinSinkKg,
      spot: TrimSpot.fins,
    );
    const tank = TrimElement(
      id: 'tank',
      label: 'AL80',
      kind: TrimElementKind.tank,
      sinkKg: -1.4,
      spot: TrimSpot.backTank,
      valveSinkKg: 0.7,
    );
    const steel = TrimElement(
      id: 'steel',
      label: 'Steel 15',
      kind: TrimElementKind.tank,
      sinkKg: 1.5,
      spot: TrimSpot.backTank,
      valveSinkKg: 0.7,
    );
    TrimTryoutController of(List<TrimElement> elements, {double net = -1}) {
      final scene = TrimScene(
        elements: elements,
        modelNetKg: net,
        liftSpot: TrimSpot.wing,
        body: body,
        timestamp: 0,
        suitLiftKg: 7,
      );
      final c = TrimTryoutController(
        sceneAt: (_) => scene,
        openingTimestamp: 0,
      );
      addTearDown(c.dispose);
      return c;
    }

    final rigs = <TrimFixKind, TrimTryoutController Function()>{
      TrimFixKind.lessLead: () =>
          of([tank, lead('belt', 8, TrimSpot.waist), fins], net: -3),
      TrimFixKind.tankHeight: () =>
          of([tank, lead('belt', 8, TrimSpot.waist), fins]),
      TrimFixKind.moveLead: () => of([
        steel,
        lead('plate', 3, TrimSpot.backplate),
        lead('trim', 4, TrimSpot.trimPockets),
      ]),
      TrimFixKind.moveAcross: () => of([
        tank,
        lead('left', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
        lead('trim', 2, TrimSpot.trimPockets),
      ]),
    };
    TrimFix fixOf(TrimTryoutController c, TrimFixKind kind) =>
        c.fixes(0.5).firstWhere((f) => f.kind == kind);

    test('after Apply the try-out is where the fix said it would be', () {
      for (final MapEntry(key: kind, value: make) in rigs.entries) {
        final c = make();
        final fix = fixOf(c, kind);
        c.applyFix(fix);
        expect(
          c.result.pitchKgM,
          closeTo(fix.result.pitchKgM, 1e-6),
          reason: '$kind',
        );
        expect(
          c.result.rollKgM,
          closeTo(fix.result.rollKgM, 1e-6),
          reason: '$kind',
        );
      }
    });

    test('moved lead joins a row at the same pocket and side', () {
      final c = of([
        tank,
        lead('belt', 8, TrimSpot.waist),
        lead('trim', 1, TrimSpot.trimPockets),
        fins,
      ]);
      final fix = fixOf(c, TrimFixKind.moveLead);
      expect(fix.to, TrimSpot.trimPockets);
      c.applyFix(fix);
      expect(c.leadRows.map((r) => r.id), ['belt', 'trim']);
      expect(
        c.leadRows.singleWhere((r) => r.id == 'trim').kg,
        closeTo(1 + fix.kg!, 1e-9),
      );
      expect(c.leadTotalKg, closeTo(9, 1e-9));
    });

    test('moved lead with no row to join adds one, named for its pocket', () {
      final c = rigs[TrimFixKind.moveLead]!();
      final fix = fixOf(c, TrimFixKind.moveLead);
      c.applyFix(fix);
      final added = c.leadRows.last;
      expect(c.leadRows, hasLength(3));
      expect(added.spot, TrimSpot.hipPockets);
      expect(added.lateral, TrimLateral.centre);
      expect(added.label, isEmpty);
      expect(added.kg, closeTo(fix.kg!, 1e-9));
    });

    test('lead moved across joins the other side, or adds a row there', () {
      final c = rigs[TrimFixKind.moveAcross]!();
      final fix = fixOf(c, TrimFixKind.moveAcross);
      c.applyFix(fix);
      final hips = c.leadRows.where((r) => r.spot == TrimSpot.hipPockets);
      expect(hips.map((r) => r.lateral), [TrimLateral.left, TrimLateral.right]);
      expect(hips.last.kg, closeTo(fix.kg!, 1e-9));
      expect(hips.first.kg, closeTo(3 - fix.kg!, 1e-9));
    });

    test('a row a fix empties is removed', () {
      final c = of([
        tank,
        lead('ankle', 1, TrimSpot.ankles),
        lead('plate', 6, TrimSpot.backplate),
        fins,
      ]);
      final fix = fixOf(c, TrimFixKind.moveLead);
      // The whole kilo moves, or the test rig is wrong.
      expect(fix.from, TrimSpot.ankles);
      expect(fix.kg, 1);
      c.select('ankle');
      c.applyFix(fix);
      expect(c.leadRows.map((r) => r.spot), [
        TrimSpot.backplate,
        TrimSpot.trimPockets,
      ]);
      expect(c.leadTotalKg, closeTo(7, 1e-9));
      expect(c.selectedId, isNull);
    });

    test('only less lead changes the total', () {
      for (final MapEntry(key: kind, value: make) in rigs.entries) {
        final c = make();
        final before = c.leadTotalKg;
        final fix = fixOf(c, kind);
        c.applyFix(fix);
        expect(
          c.leadTotalKg,
          closeTo(
            kind == TrimFixKind.lessLead ? before - fix.kg! : before,
            1e-9,
          ),
          reason: '$kind',
        );
      }
    });

    test('a fins fix does nothing', () {
      final c = rigs[TrimFixKind.tankHeight]!();
      final fins = c
          .fixes(0.5)
          .firstWhere((f) => f.kind == TrimFixKind.lighterFins);
      var notified = 0;
      c.addListener(() => notified++);
      final before = c.result.pitchKgM;
      c.applyFix(fins);
      expect(c.result.pitchKgM, before);
      expect(notified, 0);
    });

    test('Apply notifies once, and Reset undoes it', () {
      final c = rigs[TrimFixKind.moveLead]!();
      final before = c.result.pitchKgM;
      var notified = 0;
      c.addListener(() => notified++);
      c.applyFix(fixOf(c, TrimFixKind.moveLead));
      expect(notified, 1);
      c.reset();
      expect(c.result.pitchKgM, closeTo(before, 1e-9));
      expect(c.leadRows, hasLength(2));
    });
  });

  group('what the page shows of the try-out (issue #5249)', () {
    test('isChanged follows every kind of edit and Reset clears it', () {
      final c = controller();
      addTearDown(c.dispose);
      expect(c.isChanged, isFalse);
      for (final edit in <void Function()>[
        () => c.setLeadKg('lead', 9),
        () => c.setLeadSpot('lead', TrimSpot.hipPockets),
        () => c.setLeadSide('lead', TrimLateral.left),
        // Gear only swaps sides; it does not move.
        () => c.setSide('light', TrimLateral.right),
        () => c.setPose(TrimPose(armReach: 1, kneeBendDeg: 0)),
        () => c.setTankShift(0.05),
        () => c.addTestItem('Reel', 0.3),
        () => c.setTimestamp(0),
        c.addLeadRow,
        () => c.removeLeadRow('lead'),
      ]) {
        edit();
        expect(c.isChanged, isTrue);
        c.reset();
        expect(c.isChanged, isFalse);
      }
    });

    test('an edit put back by hand is not a change', () {
      final c = controller();
      addTearDown(c.dispose);
      c.setLeadKg('lead', 9);
      c.setLeadKg('lead', 6);
      expect(c.isChanged, isFalse);
    });

    test('select picks, the same id again clears, and it notifies', () {
      final c = controller();
      addTearDown(c.dispose);
      var notified = 0;
      c.addListener(() => notified++);
      expect(c.selectedId, isNull);
      c.select('lead');
      expect(c.selectedId, 'lead');
      c.select('light');
      expect(c.selectedId, 'light');
      c.select('light');
      expect(c.selectedId, isNull);
      c.select('lead');
      c.select(null);
      expect(c.selectedId, isNull);
      expect(notified, 5);
    });

    test('selecting is not a change, and Reset clears it', () {
      final c = controller();
      addTearDown(c.dispose);
      c.select('lead');
      expect(c.isChanged, isFalse);
      c.reset();
      expect(c.selectedId, isNull);
    });

    test('a selected weight that is removed is no longer selected', () {
      final c = controller();
      addTearDown(c.dispose);
      c.select('lead');
      c.removeLeadRow('lead');
      expect(c.selectedId, isNull);
    });
  });
}
