import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_placement.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/domain/trim_fixes.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fixes_list.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_level_me.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_app.dart';

/// Level me (issue #5249): the fixes, each with Apply, worked out from the
/// try-out as it is now.
void main() {
  final l10n = AppLocalizationsEn();
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(
    AppSettings(weightUnit: WeightUnit.pounds, depthUnit: DepthUnit.feet),
  );
  final body = TrimBody(heightCm: 175, bodyMassKg: 80);

  TrimElement lead(String id, double kg, TrimSpot spot) => TrimElement(
    id: id,
    label: id,
    kind: TrimElementKind.lead,
    sinkKg: kg,
    spot: spot,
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
  // Feet-heavy: a slide, other fins and a lead move are all offered.
  final feetHeavy = [tank, lead('belt', 8, TrimSpot.waist), fins];
  final level = [
    tank,
    lead('hips', 4, TrimSpot.hipPockets),
    lead('trim', 2, TrimSpot.trimPockets),
  ];

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester,
    List<TrimElement> elements, {
    UnitFormatter units = metric,
    double width = 900,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scene = TrimScene(
      elements: elements,
      modelNetKg: -1,
      liftSpot: TrimSpot.wing,
      body: body,
      timestamp: 0,
      suitLiftKg: 7,
    );
    controller = TrimTryoutController(
      sceneAt: (_) => scene,
      openingTimestamp: 0,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Align(
          alignment: Alignment.topRight,
          child: TrimLevelMe(controller: controller, units: units),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(TrimLevelMe.buttonKey));
    await tester.pumpAndSettle();
  }

  List<TrimFix> fixes([UnitFormatter units = metric]) =>
      controller.fixes(trimLeadStepKg(units));
  String textOf(TrimFix f, [UnitFormatter units = metric]) =>
      trimFixText(f, units, l10n);

  testWidgets('the button counts the fixes', (tester) async {
    await pump(tester, feetHeavy);
    expect(fixes(), hasLength(3));
    expect(find.text('Level me: 3 fixes'), findsOneWidget);
  });

  testWidgets('level with no fix, it says Level and is not a button', (
    tester,
  ) async {
    await pump(tester, level);
    expect(find.byKey(TrimLevelMe.buttonKey), findsNothing);
    expect(find.text('Level'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('the fixes list each change and where it leads', (tester) async {
    await pump(tester, feetHeavy);
    await open(tester);
    for (final f in fixes()) {
      expect(find.text(textOf(f)), findsOneWidget);
    }
    expect(find.textContaining('Then: '), findsNWidgets(3));
  });

  testWidgets('Apply makes the fix and the list is worked out again', (
    tester,
  ) async {
    await pump(tester, feetHeavy);
    await open(tester);
    final index = fixes().indexWhere((f) => f.kind == TrimFixKind.moveLead);
    final promised = fixes()[index];
    final label = textOf(promised);
    await tester.tap(find.byKey(TrimLevelMe.applyKey(index)));
    await tester.pumpAndSettle();
    expect(controller.result.pitchKgM, closeTo(promised.result.pitchKgM, 1e-6));
    // Still open, showing what would help now: the verdict it promised,
    // and the fixes for the rig as it then is.
    expect(label, isNotEmpty);
    expect(find.text(trimVerdictLine(promised.result, l10n)), findsWidgets);
    for (final f in fixes()) {
      expect(find.text(textOf(f)), findsOneWidget);
    }
  });

  testWidgets('a weight changed by hand while it is open changes the fixes '
      'shown', (tester) async {
    await pump(tester, feetHeavy);
    await open(tester);
    final before = [for (final f in fixes()) textOf(f)];
    controller.setLeadSpot('belt', TrimSpot.trimPockets);
    await tester.pumpAndSettle();
    final after = [for (final f in fixes()) textOf(f)];
    expect(after, isNot(before));
    for (final text in after) {
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('a fins fix is advice, with no Apply', (tester) async {
    await pump(tester, feetHeavy);
    await open(tester);
    final list = fixes();
    final finsAt = list.indexWhere((f) => f.kind == TrimFixKind.lighterFins);
    expect(finsAt, isNonNegative);
    expect(find.byKey(TrimLevelMe.applyKey(finsAt)), findsNothing);
    expect(find.text('Apply'), findsNWidgets(list.length - 1));
  });

  testWidgets('with nothing left it says the diver is level', (tester) async {
    // Level fore and aft, but every hip weight on the left.
    await pump(tester, [
      tank,
      const TrimElement(
        id: 'hips',
        label: 'hips',
        kind: TrimElementKind.lead,
        sinkKg: 4,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.left,
      ),
      lead('trim', 2, TrimSpot.trimPockets),
    ]);
    expect(fixes().map((f) => f.kind), [TrimFixKind.moveAcross]);
    await open(tester);
    await tester.tap(find.byKey(TrimLevelMe.applyKey(0)));
    await tester.pumpAndSettle();
    expect(fixes(), isEmpty);
    expect(find.text('Apply'), findsNothing);
    // In the list and, behind it, where the button was.
    expect(find.text('Level'), findsNWidgets(3));
  });

  testWidgets('the header gives the verdict and the moments in the diver '
      'unit', (tester) async {
    await pump(tester, feetHeavy, units: imperial);
    await open(tester);
    expect(find.text(trimVerdictLine(controller.result, l10n)), findsWidgets);
    expect(find.textContaining('lb·ft'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('lb·ft'), findsNothing);
  });

  testWidgets('under 600 wide it opens as a bottom sheet', (tester) async {
    await pump(tester, feetHeavy, width: 390);
    await open(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('from 600 wide it opens beside the button, not as a sheet', (
    tester,
  ) async {
    await pump(tester, feetHeavy);
    await open(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('a metric diver reads the moments in kg m, with the locale '
      'decimal mark', (tester) async {
    final previous = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previous);
    Intl.defaultLocale = 'de';
    await pump(tester, feetHeavy);
    await open(tester);
    final pitch = controller.result.pitchKgM
        .toStringAsFixed(2)
        .replaceFirst('.', ',');
    expect(find.textContaining('$pitch kg·m'), findsOneWidget);
  });
}
