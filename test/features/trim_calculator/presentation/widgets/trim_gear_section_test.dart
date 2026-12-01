import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_section.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_side_switch.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_test_item_form.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

import '../../../../helpers/test_app.dart';

/// Gear (issue #5249): every item that is not a weight row, saying whether
/// it sinks or floats, the light ones tucked behind one row.
void main() {
  const metric = UnitFormatter(AppSettings());

  TrimElement gear(
    String id,
    double kg,
    TrimSpot spot, {
    String? label,
    TrimLateral lateral = TrimLateral.centre,
    TrimElementKind kind = TrimElementKind.gear,
  }) => TrimElement(
    id: id,
    label: label ?? id,
    kind: kind,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
  );

  final plate = gear('plate', 0.8, TrimSpot.backplate, label: 'Backplate');
  final boots = gear('boots', -1.3, TrimSpot.feet, label: 'Boots');
  final light = gear(
    'light',
    0.6,
    TrimSpot.hipPockets,
    label: 'Canister light',
    lateral: TrimLateral.left,
  );
  final tank = gear(
    'tank',
    -1.4,
    TrimSpot.backTank,
    label: 'AL80',
    kind: TrimElementKind.tank,
  );
  final weight = gear(
    'weight',
    4,
    TrimSpot.hipPockets,
    label: 'Pockets',
    kind: TrimElementKind.lead,
  );

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester, {
    List<TrimElement>? rig,
    double width = 360,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final elements = rig ?? [plate, boots, light, tank, weight];
    controller = TrimTryoutController(
      sceneAt: (t) => TrimScene(
        elements: elements,
        modelNetKg: -1,
        liftSpot: TrimSpot.wing,
        body: TrimBody(heightCm: 175, bodyMassKg: 80),
        timestamp: t ?? 0,
      ),
      openingTimestamp: 0,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: TrimGearSection(controller: controller, units: metric),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inRow(String id, Finder what) => find.descendant(
    of: find.byKey(TrimGearSection.rowKey(id)),
    matching: what,
  );
  TrimElement el(String id) =>
      controller.scene.elements.singleWhere((e) => e.id == id);

  testWidgets('it is called Gear and lists what is not a weight', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Gear'), findsOneWidget);
    for (final id in ['plate', 'boots', 'light', 'tank']) {
      expect(find.byKey(TrimGearSection.rowKey(id)), findsOneWidget);
    }
    expect(find.byKey(TrimGearSection.rowKey('weight')), findsNothing);
  });

  testWidgets('gear says whether it sinks or floats, and by how much', (
    tester,
  ) async {
    await pump(tester);
    expect(inRow('plate', find.text('Sinks 0.8 kg')), findsOneWidget);
    expect(inRow('boots', find.text('Floats 1.3 kg')), findsOneWidget);
  });

  testWidgets('gear on a pocket with sides swaps Left and Right, never Split', (
    tester,
  ) async {
    await pump(tester);
    expect(inRow('light', find.byType(TrimSideSwitch)), findsOneWidget);
    expect(inRow('light', find.text('Split')), findsNothing);
    await tester.tap(inRow('light', find.text('Right')));
    await tester.pump();
    expect(el('light').lateral, TrimLateral.right);
  });

  testWidgets('a cylinder and centred gear show where they are, with no '
      'controls', (tester) async {
    await pump(tester);
    for (final id in ['tank', 'plate']) {
      expect(inRow(id, find.byType(TrimSideSwitch)), findsNothing);
      expect(inRow(id, find.byType(DropdownButton<TrimSpot>)), findsNothing);
    }
    expect(inRow('plate', find.text('Backplate')), findsWidgets);
  });

  testWidgets('light items sit behind one row that opens in place', (
    tester,
  ) async {
    await pump(
      tester,
      rig: [
        plate,
        boots,
        for (var i = 0; i < 6; i++)
          gear('light-$i', i.isEven ? 0 : 0.05, TrimSpot.chestClip),
      ],
    );
    expect(find.text('6 more light items'), findsOneWidget);
    expect(find.byKey(TrimGearSection.rowKey('light-0')), findsNothing);
    await tester.tap(find.byKey(TrimGearSection.lightKey));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(TrimGearSection.rowKey('light-$i')), findsOneWidget);
    }
    // Still after the named ones.
    expect(
      tester.getTopLeft(find.byKey(TrimGearSection.rowKey('light-0'))).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(TrimGearSection.rowKey('boots'))).dy,
      ),
    );
    await tester.tap(find.byKey(TrimGearSection.lightKey));
    await tester.pump();
    expect(find.byKey(TrimGearSection.rowKey('light-0')), findsNothing);
  });

  testWidgets('with nothing light there is no such row', (tester) async {
    await pump(tester);
    expect(find.byKey(TrimGearSection.lightKey), findsNothing);
  });

  testWidgets('Try an item adds a test item that can move, take a side and '
      'be removed', (tester) async {
    await pump(tester, width: 400);
    expect(find.byType(TrimTestItemForm), findsNothing);
    await tester.tap(find.byKey(TrimGearSection.tryKey));
    await tester.pump();
    await tester.enterText(find.byKey(TrimTestItemForm.nameKey), 'Reel');
    await tester.enterText(find.byKey(TrimTestItemForm.weightKey), '0.3');
    await tester.tap(find.text('Add test item'));
    await tester.pump();
    final reel = controller.scene.elements.singleWhere(
      (e) => e.kind == TrimElementKind.test,
    );
    expect(inRow(reel.id, find.text('Reel')), findsOneWidget);

    await tester.tap(find.byKey(TrimGearSection.spotKey(reel.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hip pockets').last);
    await tester.pumpAndSettle();
    expect(el(reel.id).spot, TrimSpot.hipPockets);

    await tester.tap(inRow(reel.id, find.text('Split')));
    await tester.pump();
    expect(el(reel.id).lateral, TrimLateral.centre);
    await tester.tap(inRow(reel.id, find.text('Left')));
    await tester.pump();
    expect(el(reel.id).lateral, TrimLateral.left);

    await tester.tap(find.byKey(TrimGearSection.removeKey(reel.id)));
    await tester.pump();
    expect(find.byKey(TrimGearSection.rowKey(reel.id)), findsNothing);
  });

  testWidgets('the test item form keeps its weight field short', (
    tester,
  ) async {
    await pump(tester, width: 700);
    await tester.tap(find.byKey(TrimGearSection.tryKey));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(TrimTestItemForm.weightKey)).width,
      lessThanOrEqualTo(TrimTestItemForm.weightWidth),
    );
    expect(
      tester.getSize(find.byKey(TrimTestItemForm.nameKey)).width,
      greaterThan(TrimTestItemForm.weightWidth * 3),
    );
  });

  testWidgets('tapping a row selects that piece', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Canister light'));
    await tester.pump();
    expect(controller.selectedId, 'light');
  });

  testWidgets('with no gear it shows only the heading and Try an item', (
    tester,
  ) async {
    await pump(tester, rig: [weight]);
    expect(find.text('Gear'), findsOneWidget);
    expect(find.byKey(TrimGearSection.tryKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'thirty items with long names at 2x text in 328 wide do not overflow',
    (tester) async {
      await pump(
        tester,
        textScale: 2,
        rig: [
          for (var i = 0; i < 30; i++)
            gear(
              'g$i',
              i.isEven ? 0.6 : -0.6,
              i % 3 == 0 ? TrimSpot.hipPockets : TrimSpot.backplate,
              label: 'A long name for a piece of dive gear, number $i',
              lateral: i % 3 == 0 ? TrimLateral.left : TrimLateral.centre,
            ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(TrimSideSwitch), findsNWidgets(10));
    },
  );

  testWidgets('a cylinder is weighed whole, valve included', (tester) async {
    await pump(
      tester,
      rig: const [
        TrimElement(
          id: 'steel',
          label: 'Steel 12',
          kind: TrimElementKind.tank,
          sinkKg: 1.0,
          spot: TrimSpot.backTank,
          valveSinkKg: 0.7,
        ),
      ],
    );
    expect(inRow('steel', find.text('Sinks 1.7 kg')), findsOneWidget);
  });

  testWidgets('a light item picked on a diver opens the light list to show '
      'it', (tester) async {
    await pump(
      tester,
      rig: [
        plate,
        gear('cutter', 0.05, TrimSpot.hipPockets, lateral: TrimLateral.left),
      ],
    );
    expect(find.byKey(TrimGearSection.rowKey('cutter')), findsNothing);
    controller.select('cutter', fromStage: true);
    await tester.pump();
    expect(find.byKey(TrimGearSection.rowKey('cutter')), findsOneWidget);
  });
}
