import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_editor.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/rig_composer.dart';

import '../../../helpers/folded_groups.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// The rig editor both the Weight Calculator and the Trim Calculator host,
/// sharing one rig (issue #5028).
void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    int editors = 1,
    bool showProfile = false,
    bool framed = true,
    bool sliders = false,
    double width = 900,
    List<EquipmentItem> equipment = const [],
    List<Object> overrides = const [],
  }) async {
    tester.view.physicalSize = Size(width, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = await getBaseOverrides(
      tankPresets: [TankPresetEntity.fromBuiltIn(TankPresets.al80)],
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          weightObservationsProvider.overrideWith((ref) async => const []),
          allEquipmentProvider.overrideWith((ref) async => equipment),
          activeEquipmentProvider.overrideWith((ref) async => equipment),
          latestDiverWeightProvider.overrideWith((ref) async => null),
          latestDiverHeightProvider.overrideWith((ref) async => null),
          latestDiverBodyFatProvider.overrideWith((ref) async => null),
          diverBodyProfileProvider.overrideWith(
            (ref) async => (sex: null, ageYears: null),
          ),
          ...overrides,
        ],
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (var i = 0; i < editors; i++)
                PlanRigEditor(showProfile: showProfile, framed: framed),
              if (sliders) const PlanRigProfileSliders(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(PlanRigEditor).first),
    );
  }

  Finder bodyWeight() =>
      find.widgetWithText(TextField, 'Body Weight (optional)');

  testWidgets('a body weight typed in one editor shows in the other', (
    tester,
  ) async {
    final container = await pump(tester, editors: 2);
    await tester.enterText(bodyWeight().first, '82');
    await tester.pumpAndSettle();
    expect(container.read(planRigNotifierProvider).bodyWeightText, '82');
    final second = tester.widget<TextField>(bodyWeight().last);
    expect(second.controller!.text, '82');
  });

  testWidgets('a change to the shared rig shows in the editor', (tester) async {
    final container = await pump(tester);
    container.read(planRigNotifierProvider.notifier).setWater(WaterType.fresh);
    await tester.pumpAndSettle();
    expect(container.read(planRigNotifierProvider).water, WaterType.fresh);
    expect(find.byType(PlanRigEditor), findsOneWidget);
  });

  testWidgets('the first cylinder is offered once', (tester) async {
    final container = await pump(tester, editors: 2);
    expect(container.read(planRigNotifierProvider).tanks, hasLength(1));
  });

  testWidgets('showProfile adds the depth and bottom time fields', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(PlanRigProfileFields.depthKey), findsNothing);
    await pump(tester, showProfile: true);
    expect(find.byKey(PlanRigProfileFields.depthKey), findsOneWidget);
    expect(find.byKey(PlanRigProfileFields.bottomKey), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
  });

  group('sized for what they hold (issue #5249)', () {
    Finder field(String label) => find.widgetWithText(TextField, label);
    const body = [
      'Body Weight (optional)',
      'Height (optional)',
      'Body fat (%)',
    ];

    testWidgets('body weight, height and body fat are short, on one line', (
      tester,
    ) async {
      await pump(tester);
      for (final label in body) {
        expect(
          tester.getSize(field(label)).width,
          lessThanOrEqualTo(RigComposer.bodyFieldWidth),
          reason: label,
        );
      }
      expect(
        tester.getTopLeft(field(body.first)).dy,
        tester.getTopLeft(field(body.last)).dy,
      );
    });

    testWidgets('at 320 wide the body fields wrap without overflow', (
      tester,
    ) async {
      await pump(tester, width: 320, showProfile: true);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(field(body.last)).dy,
        greaterThan(tester.getTopLeft(field(body.first)).dy),
      );
    });

    testWidgets('a cylinder dropdown is as wide as its choice, not the row', (
      tester,
    ) async {
      await pump(tester);
      expect(
        tester
            .getSize(find.byType(DropdownButtonFormField<TankPresetEntity>))
            .width,
        lessThan(320),
      );
    });

    testWidgets('unframed, it draws no card of its own', (tester) async {
      await pump(tester);
      expect(find.byType(Card), findsOneWidget);
      await pump(tester, framed: false);
      expect(find.byType(Card), findsNothing);
    });
  });

  group('depth and bottom time as typed fields (issue #5249)', () {
    Finder input(Key key) => find.descendant(
      of: find.byKey(key),
      matching: find.byType(EditableText),
    );
    String text(WidgetTester tester, Key key) =>
        tester.widget<EditableText>(input(key)).controller.text;

    testWidgets('they show the rig and typing sets it', (tester) async {
      final container = await pump(tester, showProfile: true);
      final rig = container.read(planRigNotifierProvider);
      expect(
        text(tester, PlanRigProfileFields.depthKey),
        '${rig.maxDepthM.round()}',
      );
      expect(
        text(tester, PlanRigProfileFields.bottomKey),
        '${rig.bottomMinutes}',
      );
      await tester.enterText(input(PlanRigProfileFields.depthKey), '30');
      await tester.enterText(input(PlanRigProfileFields.bottomKey), '25');
      await tester.pump();
      expect(container.read(planRigNotifierProvider).maxDepthM, 30);
      expect(container.read(planRigNotifierProvider).bottomMinutes, 25);
    });

    testWidgets('a diver in feet types feet and the rig takes metres', (
      tester,
    ) async {
      final container = await pump(
        tester,
        showProfile: true,
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings(depthUnit: DepthUnit.feet)),
          ),
        ],
      );
      expect(find.text('ft'), findsOneWidget);
      await tester.enterText(input(PlanRigProfileFields.depthKey), '60');
      await tester.pump();
      expect(
        container.read(planRigNotifierProvider).maxDepthM,
        closeTo(18.29, 0.01),
      );
    });

    testWidgets('a value outside its bounds is marked and not sent', (
      tester,
    ) async {
      final container = await pump(tester, showProfile: true);
      final before = container.read(planRigNotifierProvider);
      for (final bad in ['4', '61', '', 'x']) {
        await tester.enterText(input(PlanRigProfileFields.depthKey), bad);
        await tester.pump();
      }
      for (final bad in ['4', '91', '12.5']) {
        await tester.enterText(input(PlanRigProfileFields.bottomKey), bad);
        await tester.pump();
      }
      final after = container.read(planRigNotifierProvider);
      expect(after.maxDepthM, before.maxDepthM);
      expect(after.bottomMinutes, before.bottomMinutes);
    });

    testWidgets('a rig changed elsewhere updates the fields', (tester) async {
      final container = await pump(tester, showProfile: true);
      container.read(planRigNotifierProvider.notifier)
        ..setMaxDepth(40)
        ..setBottomMinutes(33);
      await tester.pumpAndSettle();
      expect(text(tester, PlanRigProfileFields.depthKey), '40');
      expect(text(tester, PlanRigProfileFields.bottomKey), '33');
    });
  });

  testWidgets('gear removed while an add is under way stays removed', (
    tester,
  ) async {
    const suit = EquipmentItem(
      id: 'suit',
      name: '5mm Suit',
      type: EquipmentType.wetsuit,
    );
    const light = EquipmentItem(
      id: 'light',
      name: 'Light',
      type: EquipmentType.light,
    );
    // The diver lookup the add waits on, held open until the removal.
    final diver = Completer<String?>();
    final container = await pump(
      tester,
      equipment: const [suit, light],
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) => diver.future),
      ],
    );
    final rig = container.read(planRigNotifierProvider.notifier)
      ..setGear(const [light], const [GearProvenance(equipmentId: 'light')]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add gear'));
    await tester.pumpAndSettle();
    await openFoldedGroups(tester);
    await tester.tap(find.text('5mm Suit').last);
    await tester.pump();
    rig.removeGear(light);
    diver.complete(null);
    await tester.pumpAndSettle();
    final gear = container.read(planRigNotifierProvider).gear;
    expect(gear.map((g) => g.id), ['suit']);
  });

  testWidgets('the Weight Calculator sliders keep the fields bounds', (
    tester,
  ) async {
    await pump(tester, sliders: true);
    final depth = tester.widget<Slider>(
      find.byKey(PlanRigProfileSliders.depthKey),
    );
    final bottom = tester.widget<Slider>(
      find.byKey(PlanRigProfileSliders.bottomKey),
    );
    expect(depth.min, PlanRigProfileFields.minDepthM);
    expect(depth.max, PlanRigProfileFields.maxDepthM);
    expect(bottom.min, PlanRigProfileFields.minMinutes);
    expect(bottom.max, PlanRigProfileFields.maxMinutes);
  });
}
