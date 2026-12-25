import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_tank_list.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_list.dart';
import 'package:submersion/features/planner/presentation/panes/plan_editor_pane.dart';
import 'package:submersion/features/planner/presentation/panes/plan_results_pane.dart';
import 'package:submersion/features/planner/presentation/panes/plan_setup_accordion.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/source_dive_deco_provider.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_summary.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_source_dive_compare_strip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/info_sheets.dart';
import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final overrides = [
    ...plannerResultsInline(),
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
  ];

  testWidgets('PlanStatTile shows label and value', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlanStatTile(label: 'Runtime', value: "46'"),
        ),
      ),
    );
    expect(find.text('RUNTIME'), findsOneWidget);
    expect(find.text("46'"), findsOneWidget);
  });

  testWidgets('editor pane stacks tanks, segments, setup', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const SizedBox(width: 320, child: PlanEditorPane()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SegmentList), findsOneWidget);
    expect(find.byType(PlanTankList), findsOneWidget);
    expect(find.byType(PlanSetupAccordion), findsOneWidget);
  });

  testWidgets('editor pane puts tanks above segments above setup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const SizedBox(width: 320, child: PlanEditorPane()),
      ),
    );
    await tester.pumpAndSettle();

    // Gas before profile: a segment's tank dropdown can only offer tanks that
    // already exist, so the cylinders have to be defined first. Asserted on
    // vertical offsets rather than presence, because presence alone passed
    // both orders.
    final tanksY = tester.getTopLeft(find.byType(PlanTankList)).dy;
    final segmentsY = tester.getTopLeft(find.byType(SegmentList)).dy;
    final setupY = tester.getTopLeft(find.byType(PlanSetupAccordion)).dy;
    expect(tanksY, lessThan(segmentsY));
    expect(segmentsY, lessThan(setupY));
  });

  testWidgets('results pane shows a compact summary reflecting the outcome', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: SizedBox(
          width: 340,
          height: 700,
          child: PlanResultsPane(controller: controller),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanResultsPane)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();
    expect(find.byType(PlanResultsSummary), findsOneWidget);
    expect(find.text('RUNTIME'), findsOneWidget);
  });
  testWidgets('the results summary carries one info icon', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: SizedBox(
          width: 340,
          height: 700,
          child: PlanResultsPane(controller: controller),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanResultsPane)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(PlanResultsSummary),
        matching: find.byType(InfoButton),
      ),
      findsOneWidget,
    );
  });

  testWidgets('large text leaves the results half of the side pane', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('fr'),
        overrides: overrides,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3.1)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              height: 500,
              child: PlanResultsPane(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final sheet = find.byType(PlanResultsSheet);
    expect(tester.getSize(sheet).height, greaterThanOrEqualTo(250));

    // The figures that do not fit scroll into view above the results.
    final summary = find.byType(PlanResultsSummary);
    expect(tester.getSize(summary).height, greaterThan(250));
    await tester.dragFrom(
      tester.getTopLeft(summary) + const Offset(40, 40),
      const Offset(0, -2000),
    );
    await tester.pump();
    expect(
      tester.getBottomLeft(summary).dy,
      lessThanOrEqualTo(tester.getTopLeft(sheet).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the comparison with the logged dive leaves the results half of '
      'the side pane', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final dive = Dive(
      id: 'source',
      dateTime: DateTime(2026, 1, 1),
      maxDepth: 40,
      tanks: [
        for (var i = 0; i < 5; i++)
          DiveTank(
            id: 'tank$i',
            name: 'Tank $i',
            volume: 12,
            startPressure: 200,
            endPressure: 60,
          ),
      ],
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          sourceDiveForPlanProvider.overrideWith((ref) async => dive),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => 300),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => 180),
          sourceDiveCnsEndProvider.overrideWith((ref) async => 12.0),
        ],
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 320,
            height: 500,
            child: PlanResultsPane(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sourceDiveOverlayToggle')), findsOneWidget);

    final sheet = find.byType(PlanResultsSheet);
    expect(tester.getSize(sheet).height, greaterThanOrEqualTo(250));

    // The rest of the comparison scrolls into view above the results.
    await tester.dragFrom(
      tester.getTopLeft(find.byType(PlanResultsSummary)) + const Offset(40, 20),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byType(PlanSourceDiveCompareStrip)).dy,
      lessThanOrEqualTo(tester.getTopLeft(sheet).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('every info icon on the results opens its sheet', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // Tall enough that the whole results column builds at once.
    tester.view.physicalSize = const Size(500, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: PlanResultsPane(controller: controller),
      ),
    );
    ProviderScope.containerOf(tester.element(find.byType(PlanResultsPane)))
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();

    // The summary, the deco schedule and the gas section at least.
    expect(await openEveryInfoSheet(tester), greaterThanOrEqualTo(3));
  });
}
