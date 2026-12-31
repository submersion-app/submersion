import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_side_switch.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weight_field.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weights_section.dart';

import '../../../../helpers/test_app.dart';

/// Weights (issue #5249): a row per weight, each a field to type in, with
/// labelled Carried in and Side.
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

  TrimElement lead(
    String id,
    double kg,
    TrimSpot spot, {
    String? label,
    TrimLateral lateral = TrimLateral.centre,
  }) => TrimElement(
    id: id,
    label: label ?? id,
    kind: TrimElementKind.lead,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
  );

  final hips = lead(
    'hips',
    3,
    TrimSpot.hipPockets,
    label: 'Pockets',
    lateral: TrimLateral.left,
  );
  final plate = lead('plate', 2, TrimSpot.backplate, label: 'Plate');

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester, {
    List<TrimElement>? rig,
    UnitFormatter units = metric,
    double? suggestedKg,
    double width = 360,
    double textScale = 1,
    String locale = 'en',
  }) async {
    tester.view.physicalSize = Size(width, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(
      sceneAt: sceneOf(rig ?? [hips, plate]),
      openingTimestamp: 0,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: Locale(locale),
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: TrimWeightsSection(
              controller: controller,
              units: units,
              suggestedKg: suggestedKg,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder fieldOf(String id) => find.descendant(
    of: find.byKey(TrimWeightsSection.fieldKey(id)),
    matching: find.byType(EditableText),
  );
  double kgOf(String id) =>
      controller.leadRows.singleWhere((r) => r.id == id).kg;
  TrimLateral sideOf(String id) =>
      controller.leadRows.singleWhere((r) => r.id == id).lateral;

  testWidgets('each weight is a field, with no plus or minus buttons', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(TrimWeightField), findsNWidgets(2));
    // The only plus is Add a weight.
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.remove), findsNothing);
  });

  testWidgets('typing a weight changes the row and the total', (tester) async {
    await pump(tester);
    expect(find.text('5.0 kg in all'), findsOneWidget);
    await tester.enterText(fieldOf('hips'), '4.5');
    await tester.pump();
    expect(kgOf('hips'), closeTo(4.5, 1e-9));
    expect(find.text('6.5 kg in all'), findsOneWidget);
  });

  testWidgets('a diver in pounds types pounds', (tester) async {
    await pump(tester, units: imperial);
    await tester.enterText(fieldOf('hips'), '10');
    await tester.pump();
    expect(kgOf('hips'), closeTo(4.536, 1e-3));
  });

  testWidgets('the section is called Weights', (tester) async {
    await pump(tester);
    expect(find.text('Weights'), findsOneWidget);
    expect(find.text('Your lead'), findsNothing);
  });

  testWidgets('the suggested total shows only when there is one', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('You need about'), findsNothing);
    await pump(tester, suggestedKg: 6);
    expect(find.text('You need about 6.0 kg.'), findsOneWidget);
  });

  testWidgets('each control has its label', (tester) async {
    await pump(tester);
    expect(find.text('Weight'), findsNWidgets(2));
    expect(find.text('Carried in'), findsNWidgets(2));
    // Only the hip pockets have sides.
    expect(find.text('Side'), findsOneWidget);
  });

  testWidgets('Side offers Left, Split and Right for a pocket with sides', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(TrimSideSwitch), findsOneWidget);
    for (final label in ['Left', 'Split', 'Right']) {
      expect(
        find.descendant(
          of: find.byKey(TrimWeightsSection.sideKey('hips')),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('Split'));
    await tester.pump();
    expect(sideOf('hips'), TrimLateral.centre);
    await tester.tap(find.text('Right'));
    await tester.pump();
    expect(sideOf('hips'), TrimLateral.right);
  });

  testWidgets('Carried in moves the weight, and a pocket without sides hides '
      'Side', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimWeightsSection.spotKey('hips')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backplate').last);
    await tester.pumpAndSettle();
    expect(
      controller.leadRows.singleWhere((r) => r.id == 'hips').spot,
      TrimSpot.backplate,
    );
    expect(find.byType(TrimSideSwitch), findsNothing);
  });

  testWidgets('Add a weight adds a row; remove takes it away', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(TrimWeightsSection.addKey));
    await tester.pump();
    expect(controller.leadRows, hasLength(3));
    await tester.tap(
      find.byKey(TrimWeightsSection.removeKey(controller.leadRows.last.id)),
    );
    await tester.pump();
    expect(controller.leadRows.map((r) => r.id), ['hips', 'plate']);
  });

  testWidgets('tapping a row selects it; again clears it', (tester) async {
    await pump(tester);
    Color? wash() => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byKey(TrimWeightsSection.rowKey('hips')),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;
    final scheme = Theme.of(
      tester.element(find.byType(TrimWeightsSection)),
    ).colorScheme;
    await tester.tap(find.text('Pockets'));
    await tester.pump();
    expect(controller.selectedId, 'hips');
    expect(wash(), scheme.secondaryContainer);
    await tester.tap(find.text('Pockets'));
    await tester.pump();
    expect(controller.selectedId, isNull);
    expect(wash(), isNot(scheme.secondaryContainer));
  });

  testWidgets('with no weights it says so above Add a weight', (tester) async {
    await pump(tester, rig: const []);
    expect(find.text('No weights yet.'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('No weights yet.')).dy,
      lessThan(tester.getTopLeft(find.byKey(TrimWeightsSection.addKey)).dy),
    );
    expect(find.text('0.0 kg in all'), findsOneWidget);
  });

  testWidgets('a long name ends in an ellipsis and keeps its full name as a '
      'tooltip', (tester) async {
    const name = 'Integrated weights in the left and right quick-release pouch';
    await pump(tester, rig: [lead('long', 3, TrimSpot.waist, label: name)]);
    expect(find.byTooltip(name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'twelve weights with long names at 2x text in 328 wide do not overflow',
    (tester) async {
      await pump(
        tester,
        width: 360,
        textScale: 2,
        locale: 'de',
        rig: [
          for (var i = 0; i < 12; i++)
            lead(
              'w$i',
              1.5 + i,
              i.isEven ? TrimSpot.hipPockets : TrimSpot.trimPockets,
              label: 'Integrated weight pouch number $i',
              lateral: TrimLateral.values[i % 3],
            ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(TrimWeightField), findsNWidgets(12));
    },
  );

  testWidgets('a Side label too long for its third ends in an ellipsis and '
      'is named in full by its tooltip', (tester) async {
    await pump(tester, locale: 'de', textScale: 2, width: 360);
    for (final label in ['Links', 'Geteilt', 'Rechts']) {
      final text = tester.widget<Text>(
        find.descendant(
          of: find.byKey(TrimWeightsSection.sideKey('hips')),
          matching: find.text(label),
        ),
      );
      expect(text.overflow, TextOverflow.ellipsis, reason: label);
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
  });
}
