import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weights_list.dart';

import '../../../../helpers/test_app.dart';

/// The Weights and gear list (issue #5028): every weight on the diver,
/// whether it sinks or floats, and where and on which side it is carried,
/// each changeable in place.
void main() {
  const metric = UnitFormatter(AppSettings());

  TrimScene sceneAt(int? t) => TrimScene(
    elements: const [
      TrimElement(
        id: 'belt',
        label: 'Belt',
        kind: TrimElementKind.lead,
        sinkKg: 6,
        spot: TrimSpot.waist,
      ),
      TrimElement(
        id: 'tank',
        label: 'AL80',
        kind: TrimElementKind.tank,
        sinkKg: -2.1,
        spot: TrimSpot.backTank,
        valveSinkKg: 0.7,
      ),
      TrimElement(
        id: 'light',
        label: 'Light',
        kind: TrimElementKind.gear,
        sinkKg: 0.5,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.left,
        movableTo: [TrimSpot.hipPockets, TrimSpot.chestClip],
      ),
      TrimElement(
        id: 'suit',
        label: 'Wetsuit',
        kind: TrimElementKind.gear,
        sinkKg: 0.5,
        spot: TrimSpot.floatPoint,
      ),
    ],
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: t ?? 0,
    suitLiftKg: 5,
  );

  late TrimTryoutController controller;

  Future<void> pump(WidgetTester tester, {double width = 400}) async {
    tester.view.physicalSize = Size(width * 2, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 0);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: TrimWeightsList(controller: controller, units: metric),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrimElement element(String id) =>
      controller.scene.elements.singleWhere((e) => e.id == id);

  testWidgets('says whether each sinks or floats, and by how much', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Sinks ${metric.formatWeight(6)}'), findsOneWidget);
    expect(find.text('Floats ${metric.formatWeight(1.4)}'), findsOneWidget);
  });

  testWidgets('a side toggle shows only where the spot has sides', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(TrimWeightsList.sideKey('belt')), findsOneWidget);
    expect(find.byKey(TrimWeightsList.sideKey('tank')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(TrimWeightsList.sideKey('belt')),
        matching: find.text('Split'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the side toggle moves a weight to one side', (tester) async {
    await pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(TrimWeightsList.sideKey('belt')),
        matching: find.text('Left'),
      ),
    );
    await tester.pumpAndSettle();
    expect(element('belt').lateral, TrimLateral.left);
  });

  testWidgets('the spot button moves a weight', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimWeightsList.spotKey('belt')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Trim pockets').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trim pockets').last);
    await tester.pumpAndSettle();
    expect(element('belt').spot, TrimSpot.trimPockets);
  });

  testWidgets('what cannot move shows its spot without a button', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(TrimWeightsList.spotKey('suit')), findsNothing);
    expect(find.byKey(TrimWeightsList.rowKey('suit')), findsOneWidget);
  });

  testWidgets('a wide list sets its rows in two columns', (tester) async {
    await pump(tester, width: 900);
    final belt = tester.getRect(find.byKey(TrimWeightsList.rowKey('belt')));
    final tank = tester.getRect(find.byKey(TrimWeightsList.rowKey('tank')));
    expect(tank.top, belt.top);
    expect(tank.left, greaterThan(belt.right));
  });

  testWidgets('a narrow list keeps one column', (tester) async {
    await pump(tester, width: 400);
    final belt = tester.getRect(find.byKey(TrimWeightsList.rowKey('belt')));
    final tank = tester.getRect(find.byKey(TrimWeightsList.rowKey('tank')));
    expect(tank.top, greaterThan(belt.bottom - 1));
  });

  testWidgets('gear swaps between left and right, never split or moved', (
    tester,
  ) async {
    await pump(tester);
    final side = find.byKey(TrimWeightsList.sideKey('light'));
    for (final middle in ['Split', 'Both']) {
      expect(
        find.descendant(of: side, matching: find.text(middle)),
        findsNothing,
      );
    }
    expect(find.byKey(TrimWeightsList.spotKey('light')), findsNothing);
    await tester.tap(find.descendant(of: side, matching: find.text('Right')));
    await tester.pumpAndSettle();
    expect(element('light').lateral, TrimLateral.right);
  });

  testWidgets('a cylinder shows where it is, with no controls', (tester) async {
    await pump(tester);
    expect(find.byKey(TrimWeightsList.spotKey('tank')), findsNothing);
    expect(find.byKey(TrimWeightsList.sideKey('tank')), findsNothing);
  });
}
