import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

import '../../../../helpers/test_app.dart';

/// Gear on this rig (issue #5028): every item but the lead rows, as worn.
void main() {
  const metric = UnitFormatter(AppSettings());

  TrimScene sceneAt(int? t) => TrimScene(
    elements: const [
      TrimElement(
        id: 'weight:belt',
        label: 'Belt',
        kind: TrimElementKind.lead,
        sinkKg: 4,
        spot: TrimSpot.waist,
      ),
      TrimElement(
        id: 'gear-lead:bp',
        label: 'Weighted backplate',
        kind: TrimElementKind.lead,
        sinkKg: 1,
        spot: TrimSpot.backplate,
        itemId: 'bp',
      ),
      TrimElement(
        id: 'gear:light',
        label: 'Light',
        kind: TrimElementKind.gear,
        sinkKg: 0.5,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.left,
      ),
      TrimElement(
        id: 'tank:a',
        label: 'AL80',
        kind: TrimElementKind.tank,
        sinkKg: -1.5,
        spot: TrimSpot.backTank,
        valveSinkKg: 0.7,
      ),
    ],
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: t ?? 0,
  );

  late TrimTryoutController controller;

  Future<void> pump(WidgetTester tester, {double width = 600}) async {
    tester.view.physicalSize = Size(width * 2, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 0);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: TrimGearCard(
            controller: controller,
            moments: const [],
            units: metric,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrimElement element(String id) =>
      controller.scene.elements.singleWhere((e) => e.id == id);

  testWidgets('lists everything but the lead rows', (tester) async {
    await pump(tester);
    expect(find.byKey(TrimGearCard.rowKey('weight:belt')), findsNothing);
    for (final id in ['gear-lead:bp', 'gear:light', 'tank:a']) {
      expect(find.byKey(TrimGearCard.rowKey(id)), findsOneWidget, reason: id);
    }
  });

  testWidgets('says whether each sinks or floats, the valve included', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Floats ${metric.formatWeight(0.8)}'), findsOneWidget);
    expect(find.text('Sinks ${metric.formatWeight(1)}'), findsOneWidget);
  });

  testWidgets('gear swaps between Left and Right only', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimGearCard.sideKey('gear:light')));
    await tester.pumpAndSettle();
    expect(find.text('Split evenly'), findsNothing);
    await tester.tap(find.text('Right').last);
    await tester.pumpAndSettle();
    expect(element('gear:light').lateral, TrimLateral.right);
  });

  testWidgets('a cylinder shows where it is, with no control', (tester) async {
    await pump(tester);
    expect(find.byKey(TrimGearCard.sideKey('tank:a')), findsNothing);
    expect(find.byKey(TrimGearCard.spotKey('tank:a')), findsNothing);
  });

  testWidgets('a test item is listed and can be removed', (tester) async {
    await pump(tester);
    controller.addTestItem('Canister', 2);
    await tester.pumpAndSettle();
    final id = controller.scene.elements
        .singleWhere((e) => e.kind == TrimElementKind.test)
        .id;
    expect(find.byKey(TrimGearCard.rowKey(id)), findsOneWidget);
    await tester.tap(find.byKey(TrimGearCard.removeKey(id)));
    await tester.pumpAndSettle();
    expect(find.byKey(TrimGearCard.rowKey(id)), findsNothing);
  });

  testWidgets('a wide card sets its rows in two columns', (tester) async {
    await pump(tester, width: 1000);
    final a = tester.getRect(find.byKey(TrimGearCard.rowKey('gear-lead:bp')));
    final b = tester.getRect(find.byKey(TrimGearCard.rowKey('gear:light')));
    expect(b.top, a.top);
    expect(b.left, greaterThan(a.right));
  });
}
