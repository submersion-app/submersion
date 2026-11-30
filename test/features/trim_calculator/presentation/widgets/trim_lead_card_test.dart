import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_lead_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

import '../../../../helpers/test_app.dart';

/// Your lead (issue #5028): a row per weight, each with labelled Weight,
/// Carried in and Side.
void main() {
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(weightUnit: WeightUnit.pounds));

  TrimScene Function(int?) sceneOf(List<TrimElement> lead) =>
      (t) => TrimScene(
        elements: lead,
        modelNetKg: -1,
        liftSpot: TrimSpot.wing,
        body: TrimBody(heightCm: 175, bodyMassKg: 80),
        timestamp: t ?? 0,
      );

  const hips = TrimElement(
    id: 'weight:hips',
    label: 'Pockets',
    kind: TrimElementKind.lead,
    sinkKg: 3,
    spot: TrimSpot.hipPockets,
    lateral: TrimLateral.left,
  );
  const plate = TrimElement(
    id: 'weight:plate',
    label: 'Plate',
    kind: TrimElementKind.lead,
    sinkKg: 2,
    spot: TrimSpot.backplate,
  );

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester, {
    List<TrimElement> lead = const [hips, plate],
    UnitFormatter units = metric,
    double? suggestedKg,
    double width = 600,
    String locale = 'en',
  }) async {
    tester.view.physicalSize = Size(width * 2, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(
      sceneAt: sceneOf(lead),
      openingTimestamp: 0,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: Locale(locale),
        child: SingleChildScrollView(
          child: TrimLeadCard(
            controller: controller,
            units: units,
            suggestedKg: suggestedKg,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inRow(String id, Finder f) =>
      find.descendant(of: find.byKey(TrimLeadCard.rowKey(id)), matching: f);

  testWidgets('each row has labelled Weight, Carried in and Side', (
    tester,
  ) async {
    await pump(tester);
    expect(inRow('weight:hips', find.text('Weight')), findsOneWidget);
    expect(inRow('weight:hips', find.text('Carried in')), findsOneWidget);
    expect(inRow('weight:hips', find.text('Side')), findsOneWidget);
    expect(inRow('weight:hips', find.text('Pockets')), findsOneWidget);
  });

  testWidgets('plus adds one step', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimLeadCard.plusKey('weight:hips')));
    await tester.pumpAndSettle();
    expect(controller.leadRows.first.kg, 3.5);
    await tester.tap(find.byKey(TrimLeadCard.minusKey('weight:hips')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TrimLeadCard.minusKey('weight:hips')));
    await tester.pumpAndSettle();
    expect(controller.leadRows.first.kg, 2.5);
  });

  testWidgets('a diver in pounds steps a whole pound, shown in lb', (
    tester,
  ) async {
    await pump(tester, units: imperial);
    await tester.tap(find.byKey(TrimLeadCard.plusKey('weight:hips')));
    await tester.pumpAndSettle();
    expect(controller.leadRows.first.kg, closeTo(3 + 0.45359237, 1e-9));
    expect(inRow('weight:hips', find.textContaining('lb')), findsWidgets);
  });

  testWidgets('Side shows only for a pocket with sides', (tester) async {
    await pump(tester);
    expect(find.byKey(TrimLeadCard.sideKey('weight:hips')), findsOneWidget);
    expect(find.byKey(TrimLeadCard.sideKey('weight:plate')), findsNothing);
  });

  testWidgets('Split evenly carries it on both sides', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimLeadCard.sideKey('weight:hips')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split evenly').last);
    await tester.pumpAndSettle();
    expect(controller.leadRows.first.lateral, TrimLateral.centre);
  });

  testWidgets('Carried in moves the weight', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimLeadCard.spotKey('weight:plate')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trim pockets').last);
    await tester.pumpAndSettle();
    expect(controller.leadRows.last.spot, TrimSpot.trimPockets);
  });

  testWidgets('Add a weight adds a row; remove takes it away', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimLeadCard.addKey));
    await tester.pumpAndSettle();
    expect(controller.leadRows, hasLength(3));
    await tester.tap(
      find.byKey(TrimLeadCard.removeKey(controller.leadRows.last.id)),
    );
    await tester.pumpAndSettle();
    expect(controller.leadRows, hasLength(2));
  });

  testWidgets('the header gives the total and what you need', (tester) async {
    await pump(tester, suggestedKg: 6);
    expect(find.textContaining(metric.formatWeight(5)), findsWidgets);
    expect(
      find.textContaining('You need about ${metric.formatWeight(6)}'),
      findsOneWidget,
    );
  });

  testWidgets('a long rig at phone width does not overflow', (tester) async {
    await pump(
      tester,
      width: 390,
      lead: [
        for (var i = 0; i < 12; i++)
          TrimElement(
            id: 'weight:$i',
            label: 'Integrated weight pocket number $i',
            kind: TrimElementKind.lead,
            sinkKg: 1,
            spot: TrimSpot.hipPockets,
            lateral: TrimLateral.right,
          ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(controller.leadRows, hasLength(12));
  });

  testWidgets('a long Side label fits a narrow phone', (tester) async {
    await pump(
      tester,
      width: 320,
      locale: 'de',
      lead: const [
        TrimElement(
          id: 'weight:split',
          label: 'Pockets',
          kind: TrimElementKind.lead,
          sinkKg: 3,
          spot: TrimSpot.hipPockets,
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(TrimLeadCard.sideKey('weight:split')), findsOneWidget);
  });
}
