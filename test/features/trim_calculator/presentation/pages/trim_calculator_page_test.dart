import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/buoyancy_twin_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trim_calculator/domain/plan_trim_source.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/providers/plan_trim_source_provider.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_dive_start.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_start.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_stage.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/pages/trim_calculator_page.dart';
import 'package:submersion/features/trim_calculator/presentation/providers/trim_calculator_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_dive_picker.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench_bar.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../dive_log/presentation/widgets/buoyancy_outcome_fixture.dart';

/// The Trim Calculator, a Planning tool (issue #5028).
void main() {
  final when = DateTime.utc(2026, 3, 15, 10);
  Dive dive(String id, int number) =>
      Dive(id: id, dateTime: when, diveNumber: number);

  Future<void> pump(
    WidgetTester tester, {
    String? diveId,
    Map<String, Dive?> dives = const {},
    Map<String, BuoyancyTwinOutcome?> outcomes = const {},
    String? latest,
    List<DiveSummary> recent = const [],
    Object? recentError,
    DiverSex? sex,
    List<Object> overrides = const [],
    PlanTrimSource? planSource,
    PlanTrimSource? Function()? planSourceOf,
    bool withCylinderPreset = true,
    Widget Function(Widget page)? host,
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width * 2, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await getBaseOverrides(
      tankPresets: [
        if (withCylinderPreset) TankPresetEntity.fromBuiltIn(TankPresets.al80),
      ],
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          weightObservationsProvider.overrideWith((ref) async => const []),
          allEquipmentProvider.overrideWith((ref) async => const []),
          activeEquipmentProvider.overrideWith((ref) async => const []),
          latestDiverBodyFatProvider.overrideWith((ref) async => null),
          planTrimSourceProvider.overrideWith(
            (ref) async => planSourceOf?.call() ?? planSource,
          ),
          trimCalculatorLatestDiveIdProvider.overrideWith(
            (ref) async => latest,
          ),
          trimCalculatorRecentDivesProvider.overrideWith(
            (ref) async => recentError == null ? recent : throw recentError,
          ),
          latestDiverHeightProvider.overrideWith((ref) async => null),
          latestDiverWeightProvider.overrideWith((ref) async => null),
          diverBodyProfileProvider.overrideWith(
            (ref) async => (sex: sex, ageYears: null),
          ),
          for (final e in dives.entries)
            diveProvider(e.key).overrideWith((ref) async => e.value),
          for (final e in outcomes.entries)
            buoyancyTwinProvider(e.key).overrideWith((ref) async => e.value),
          ...overrides,
        ],
        child: (host ?? (page) => page)(TrimCalculatorPage(diveId: diveId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the dive it is handed', (tester) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': buoyancyOutcome()},
      latest: 'other',
    );
    expect(find.text('#12'), findsOneWidget);
    expect(find.byType(TrimStage), findsOneWidget);
    expect(find.textContaining('safety-stop check'), findsOneWidget);
  });

  testWidgets('with no dive handed, opens on the latest dive', (tester) async {
    await pump(
      tester,
      dives: {'d2': dive('d2', 40)},
      outcomes: {'d2': buoyancyOutcome()},
      latest: 'd2',
    );
    await tester.tap(find.text('From a dive'));
    await tester.pumpAndSettle();
    expect(find.text('#40'), findsOneWidget);
    expect(find.byType(TrimStage), findsOneWidget);
  });

  testWidgets('an empty log says to log a dive', (tester) async {
    await pump(tester);
    await tester.tap(find.text('From a dive'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Log a dive to check its trim'), findsOneWidget);
    expect(find.byType(TrimStage), findsNothing);
  });

  testWidgets('a dive the model cannot weigh says so and keeps Change dive', (
    tester,
  ) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': null},
    );
    expect(
      find.textContaining('no cylinders or exposure suit'),
      findsOneWidget,
    );
    expect(find.byType(TrimStage), findsNothing);
    expect(find.byKey(TrimCalculatorPage.changeDiveKey), findsOneWidget);
  });

  testWidgets('a dive no longer in the log offers another', (tester) async {
    await pump(tester, diveId: 'gone', dives: {'gone': null});
    expect(find.textContaining('no longer in your log'), findsOneWidget);
    expect(find.byKey(TrimCalculatorPage.changeDiveKey), findsOneWidget);
  });

  testWidgets('a picker that cannot read the log says so plainly', (
    tester,
  ) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': buoyancyOutcome()},
      recentError: StateError('disk'),
    );
    await tester.tap(find.byKey(TrimCalculatorPage.changeDiveKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    expect(find.textContaining('disk'), findsNothing);
  });

  testWidgets('Change dive shows the picked dive', (tester) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12), 'd2': dive('d2', 40)},
      outcomes: {'d1': buoyancyOutcome(), 'd2': buoyancyOutcome()},
      recent: [
        DiveSummary(
          id: 'd2',
          dateTime: when,
          sortTimestamp: when.millisecondsSinceEpoch,
          diveNumber: 40,
        ),
      ],
    );
    await tester.tap(find.byKey(TrimCalculatorPage.changeDiveKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '#40'));
    await tester.pumpAndSettle();
    expect(find.text('#40'), findsOneWidget);
    expect(find.text('#12'), findsNothing);
  });

  testWidgets("the diver's sex reaches the figure's body", (tester) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': buoyancyOutcome()},
      sex: DiverSex.female,
    );
    final figure = tester.widget<TrimFigure>(find.byType(TrimFigure));
    expect(figure.scene.body.sex, DiverSex.female);
  });

  testWidgets('a dive that fails to load says so, not that it is gone', (
    tester,
  ) async {
    await pump(
      tester,
      diveId: 'd1',
      overrides: [
        diveProvider(
          'd1',
        ).overrideWith((ref) async => throw StateError('disk')),
      ],
    );
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    // The exception's own words are for a log, not the diver.
    expect(find.textContaining('disk'), findsNothing);
    expect(find.textContaining('no longer in your log'), findsNothing);
  });

  testWidgets('a model that fails says so, not that the rig is bare', (
    tester,
  ) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      overrides: [
        buoyancyTwinProvider(
          'd1',
        ).overrideWith((ref) async => throw StateError('model')),
      ],
    );
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    expect(find.textContaining('StateError'), findsNothing);
    expect(find.textContaining('no cylinders or exposure suit'), findsNothing);
  });

  testWidgets('a dive handed in later replaces the picked one', (tester) async {
    final dives = {
      'd1': dive('d1', 12),
      'd2': dive('d2', 40),
      'd3': dive('d3', 55),
    };
    final outcomes = {
      'd1': buoyancyOutcome(),
      'd2': buoyancyOutcome(),
      'd3': buoyancyOutcome(),
    };
    final recent = [
      DiveSummary(
        id: 'd2',
        dateTime: when,
        sortTimestamp: when.millisecondsSinceEpoch,
        diveNumber: 40,
      ),
    ];
    await pump(
      tester,
      diveId: 'd1',
      dives: dives,
      outcomes: outcomes,
      recent: recent,
    );
    await tester.tap(find.byKey(TrimCalculatorPage.changeDiveKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '#40'));
    await tester.pumpAndSettle();
    await pump(
      tester,
      diveId: 'd3',
      dives: dives,
      outcomes: outcomes,
      recent: recent,
    );
    expect(find.text('#55'), findsOneWidget);
  });

  testWidgets('a route without a dive goes back to From your gear', (
    tester,
  ) async {
    Widget page(String? diveId) => TrimCalculatorPage(diveId: diveId);
    final host = ValueNotifier<String?>('d1');
    addTearDown(host.dispose);
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': buoyancyOutcome()},
      host: (child) => ValueListenableBuilder<String?>(
        valueListenable: host,
        builder: (context, id, _) => page(id),
      ),
    );
    expect(find.byType(TrimDiveStart), findsOneWidget);
    host.value = null;
    await tester.pumpAndSettle();
    expect(find.byType(TrimGearStart), findsOneWidget);
    expect(find.byType(TrimDiveStart), findsNothing);
  });

  testWidgets('on a desktop the header names the site, where it is, and '
      'when', (tester) async {
    const units = UnitFormatter(AppSettings());
    final atSite = Dive(
      id: 'd1',
      dateTime: when,
      diveNumber: 12,
      site: const DiveSite(
        id: 's1',
        name: 'Salt Pier',
        region: 'Bonaire',
        country: 'Caribbean Netherlands',
      ),
    );
    await pump(
      tester,
      width: 1400,
      diveId: 'd1',
      dives: {'d1': atSite},
      outcomes: {'d1': buoyancyOutcome()},
    );
    expect(find.text('#12 · Salt Pier'), findsOneWidget);
    expect(find.text(atSite.site!.locationString), findsOneWidget);
    expect(
      find.text('${units.formatDate(when)} at ${units.formatTime(when)}'),
      findsOneWidget,
    );
  });

  testWidgets('on a phone the dive takes one line, its place and time in a '
      'tooltip, and the bar stays short', (tester) async {
    const units = UnitFormatter(AppSettings());
    final atSite = Dive(
      id: 'd1',
      dateTime: when,
      diveNumber: 12,
      site: const DiveSite(
        id: 's1',
        name: 'Salt Pier',
        region: 'Bonaire',
        country: 'Caribbean Netherlands',
      ),
    );
    await pump(
      tester,
      width: 360,
      diveId: 'd1',
      dives: {'d1': atSite},
      outcomes: {'d1': buoyancyOutcome()},
    );
    expect(find.text('#12 · Salt Pier'), findsOneWidget);
    expect(find.text(atSite.site!.locationString), findsNothing);
    final whenText = '${units.formatDate(when)} at ${units.formatTime(when)}';
    expect(find.text(whenText), findsNothing);
    expect(
      find.byTooltip('${atSite.site!.locationString}\n$whenText'),
      findsOneWidget,
    );
    // About 150 with the app's own font, a fifth of a 780 tall phone; the
    // test font draws every letter a full square wide, so it gets a little
    // more room. It was 352 before the bar was made compact.
    expect(
      tester.getSize(find.byType(TrimWorkbenchBar)).height,
      lessThanOrEqualTo(210),
    );
  });

  testWidgets('Reset in the header puts the try-out back', (tester) async {
    await pump(
      tester,
      diveId: 'd1',
      dives: {'d1': dive('d1', 12)},
      outcomes: {'d1': buoyancyOutcome()},
    );
    final c = tester
        .widget<TrimWorkbench>(find.byType(TrimWorkbench))
        .controller!;
    c.setPose(c.pose.copyWith(armReach: 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TrimCalculatorPage.resetKey));
    await tester.pumpAndSettle();
    expect(c.pose.armReach, TrimPose.standard.armReach);
  });

  testWidgets('a re-read of the same dive keeps the try-out', (tester) async {
    var number = 12;
    await pump(
      tester,
      diveId: 'd1',
      overrides: [
        // A new instance on every read, as the repository returns.
        diveProvider('d1').overrideWith((ref) async => dive('d1', number)),
        buoyancyTwinProvider(
          'd1',
        ).overrideWith((ref) async => buoyancyOutcome()),
      ],
    );
    TrimTryoutController controller() =>
        tester.widget<TrimWorkbench>(find.byType(TrimWorkbench)).controller!;
    ProviderContainer container() => ProviderScope.containerOf(
      tester.element(find.byType(TrimCalculatorPage)),
    );
    final before = controller();
    before.setPose(before.pose.copyWith(armReach: 0));
    // Another dive saved, or a sync applied: this dive is read again as is.
    container()
      ..invalidate(diveProvider('d1'))
      ..invalidate(buoyancyTwinProvider('d1'));
    await tester.pumpAndSettle();
    expect(identical(controller(), before), isTrue);
    expect(controller().pose.armReach, 0);
    // A change to this dive starts the try-out over on it.
    number = 13;
    container()
      ..invalidate(diveProvider('d1'))
      ..invalidate(buoyancyTwinProvider('d1'));
    await tester.pumpAndSettle();
    expect(identical(controller(), before), isFalse);
    expect(find.text('#13'), findsOneWidget);
  });

  testWidgets('the hidden start takes no keyboard focus', (tester) async {
    await pump(
      tester,
      planSource: PlanTrimSource(
        dive: planTrimDive(const PlanRig()),
        outcome: buoyancyOutcome(),
        suggestedKg: 6,
        seedRows: const [],
      ),
      dives: {'d2': dive('d2', 40)},
      outcomes: {'d2': buoyancyOutcome()},
      latest: 'd2',
    );
    await tester.tap(find.text('From a dive'));
    await tester.pumpAndSettle();
    final hidden = tester.widgetList<EditableText>(
      find.descendant(
        of: find.byType(TrimGearStart, skipOffstage: false),
        matching: find.byType(EditableText, skipOffstage: false),
        skipOffstage: false,
      ),
    );
    expect(hidden, isNotEmpty);
    for (final field in hidden) {
      expect(field.focusNode.canRequestFocus, isFalse);
    }
    final shown = tester.widgetList<EditableText>(
      find.descendant(
        of: find.byType(TrimDiveStart),
        matching: find.byType(EditableText),
      ),
    );
    for (final field in shown) {
      expect(field.focusNode.canRequestFocus, isTrue);
    }
  });

  group('From your gear', () {
    final source = PlanTrimSource(
      dive: planTrimDive(const PlanRig()),
      outcome: buoyancyOutcome(),
      suggestedKg: 6,
      seedRows: const [
        TrimLeadRow(
          id: 'weight:plan',
          label: '',
          kg: 6,
          spot: TrimSpot.hipPockets,
          lateral: TrimLateral.centre,
        ),
      ],
    );
    TrimTryoutController controllerOf(WidgetTester tester) =>
        tester.widget<TrimWorkbench>(find.byType(TrimWorkbench)).controller!;
    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(TrimCalculatorPage)),
        );

    testWidgets('opens on From your gear, at the safety stop', (tester) async {
      await pump(tester, planSource: source);
      expect(find.byType(TrimGearStart), findsOneWidget);
      expect(find.byType(TrimDiveStart), findsNothing);
      expect(controllerOf(tester).timestamp, isNull);
      expect(controllerOf(tester).leadRows.single.kg, 6);
    });

    testWidgets('a rig with no cylinder asks for one', (tester) async {
      await pump(tester, withCylinderPreset: false);
      expect(find.textContaining('Add a cylinder'), findsOneWidget);
      expect(find.byType(TrimStage), findsNothing);
    });

    testWidgets("switching starts and back keeps each start's edits", (
      tester,
    ) async {
      await pump(
        tester,
        planSource: source,
        dives: {'d2': dive('d2', 40)},
        outcomes: {'d2': buoyancyOutcome()},
        latest: 'd2',
      );
      controllerOf(tester).setLeadKg('weight:plan', 4);
      await tester.tap(find.text('From a dive'));
      await tester.pumpAndSettle();
      expect(find.text('#40'), findsOneWidget);
      await tester.tap(find.text('From your gear'));
      await tester.pumpAndSettle();
      expect(controllerOf(tester).leadRows.single.kg, 4);
    });

    testWidgets('Reset after a rig change puts back the lead for the rig now', (
      tester,
    ) async {
      var current = source;
      await pump(tester, planSourceOf: () => current);
      // A second cylinder: the rig now suggests 4 kg.
      current = PlanTrimSource(
        dive: source.dive,
        outcome: buoyancyOutcome(),
        suggestedKg: 4,
        seedRows: const [
          TrimLeadRow(
            id: 'weight:plan',
            label: '',
            kg: 4,
            spot: TrimSpot.hipPockets,
            lateral: TrimLateral.centre,
          ),
        ],
      );
      containerOf(tester).invalidate(planTrimSourceProvider);
      await tester.pumpAndSettle();
      // The diver's rows are kept through the rig change.
      expect(controllerOf(tester).leadRows.single.kg, 6);
      await tester.tap(find.byKey(TrimGearStart.resetKey));
      await tester.pumpAndSettle();
      expect(controllerOf(tester).leadRows.single.kg, 4);
    });

    testWidgets('another set added to the rig seeds the lead again', (
      tester,
    ) async {
      var current = source;
      await pump(tester, planSourceOf: () => current);
      final rig = containerOf(tester).read(planRigNotifierProvider.notifier)
        ..setGear(
          const [_wing],
          const [GearProvenance(equipmentId: 'wing', viaSetId: 'reef')],
        );
      await tester.pumpAndSettle();
      controllerOf(tester).setLeadKg('weight:plan', 1);
      // A second set: its weights join, so the lead starts over from both.
      current = PlanTrimSource(
        dive: source.dive,
        outcome: buoyancyOutcome(),
        suggestedKg: 6,
        seedRows: const [
          TrimLeadRow(
            id: 'weight:preset-0',
            label: '',
            kg: 5,
            spot: TrimSpot.hipPockets,
            lateral: TrimLateral.centre,
          ),
        ],
        setIds: const ['reef', 'night'],
      );
      rig.setGear(
        const [_wing, _light],
        const [
          GearProvenance(equipmentId: 'wing', viaSetId: 'reef'),
          GearProvenance(equipmentId: 'light', viaSetId: 'night'),
        ],
      );
      // The rig's frame first shows the source still loading: the old one.
      await tester.pump();
      // Then the source the new rig makes.
      containerOf(tester).invalidate(planTrimSourceProvider);
      await tester.pumpAndSettle();
      expect(controllerOf(tester).leadRows.single.kg, 5);
    });

    testWidgets('Reset clears the try-out and leaves the shared rig', (
      tester,
    ) async {
      await pump(tester, planSource: source);
      containerOf(
        tester,
      ).read(planRigNotifierProvider.notifier).setWater(WaterType.fresh);
      await tester.pumpAndSettle();
      controllerOf(tester).setLeadKg('weight:plan', 2);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(TrimGearStart.resetKey));
      await tester.pumpAndSettle();
      expect(controllerOf(tester).leadRows.single.kg, 6);
      expect(
        containerOf(tester).read(planRigNotifierProvider).water,
        WaterType.fresh,
      );
    });
  });

  group('trimDiveLabel', () {
    const units = UnitFormatter(AppSettings());

    test('names a dive by number and site, dated below', () {
      final label = trimDiveLabel(
        number: 12,
        site: 'Blue Hole',
        when: when,
        units: units,
      );
      expect(label.title, '#12 · Blue Hole');
      expect(label.subtitle, isNotNull);
    });

    test('falls back to the date with neither', () {
      final label = trimDiveLabel(
        number: null,
        site: '',
        when: when,
        units: units,
      );
      expect(label.title, units.formatDate(when));
      expect(label.subtitle, isNull);
    });
  });
}

const _wing = EquipmentItem(id: 'wing', name: 'Wing', type: EquipmentType.bcd);
const _light = EquipmentItem(
  id: 'light',
  name: 'Light',
  type: EquipmentType.light,
);
