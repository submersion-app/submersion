import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_editor.dart';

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
    List<EquipmentItem> equipment = const [],
    List<Object> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(900, 6000);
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
                PlanRigEditor(showProfile: showProfile),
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

  testWidgets('showProfile adds the depth and bottom time sliders', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(PlanRigProfileSliders.depthKey), findsNothing);
    await pump(tester, showProfile: true);
    expect(find.byKey(PlanRigProfileSliders.depthKey), findsOneWidget);
    expect(find.byKey(PlanRigProfileSliders.bottomKey), findsOneWidget);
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
}
