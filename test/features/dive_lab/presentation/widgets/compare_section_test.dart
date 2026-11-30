import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_plan_link_sitting.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/presentation/widgets/chart_zoom_controls.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/features/dive_lab/domain/entities/compare_column.dart';
import 'package:submersion/features/dive_lab/domain/entities/dive_scenario.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_intervention.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_mode.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_outcome.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_request.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_settings.dart';
import 'package:submersion/features/dive_lab/domain/services/scenario_engine.dart';
import 'package:submersion/features/dive_lab/presentation/pages/dive_lab_page.dart';
import 'package:submersion/features/dive_lab/presentation/providers/compare_providers.dart';
import 'package:submersion/features/dive_lab/presentation/providers/dive_scenario_providers.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_draft_provider.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_request_inputs_provider.dart';
import 'package:submersion/features/dive_lab/presentation/widgets/compare_section.dart';
import 'package:submersion/features/dive_lab/presentation/widgets/compare_table.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_overlay_provider.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/pump_until.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../../domain/support/synthetic_dives.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

const _diveId = 'd';
const _air = GasMix(o2: 21);

domain.DivePlan _plan() => domain.DivePlan(
  id: 'plan-1',
  name: 'Wreck',
  gfLow: 30,
  gfHigh: 70,
  tanks: const [
    DiveTank(id: 'tank-1', volume: 24, startPressure: 220, gasMix: _air),
  ],
  segments: [
    PlanSegment.travel(
      id: 'seg-1',
      fromDepth: 0,
      targetDepth: 40,
      tankId: 'tank-1',
      gasMix: _air,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'seg-2',
      depth: 40,
      durationMinutes: 25,
      tankId: 'tank-1',
      gasMix: _air,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

LinkedPlanComparison _comparison() {
  final plan = _plan();
  const config = PlanEngineConfig();
  final outcome = const PlanEngine(config: config).compute(plan);
  return LinkedPlanComparison(
    plan: plan,
    outcome: outcome,
    overlay: buildPlannedOverlay(plan, config: config, outcome: outcome),
  );
}

DiveScenario _scenario(String id, String name, DateTime when) => DiveScenario(
  id: id,
  diveId: _diveId,
  name: name,
  branchSeconds: 1800,
  mode: ScenarioMode.replay,
  interventions: const [ChangeGfIntervention(gfLow: 40, gfHigh: 85)],
  createdAt: when,
  updatedAt: when,
);

ScenarioOutcome _outcome(DiveScenario scenario) {
  final d = squareDive(depth: 40, bottomMinutes: 25);
  return const ScenarioEngine().run(
    ScenarioRequest(
      diveId: _diveId,
      depths: d.depths,
      timestamps: d.timestamps,
      diveMode: DiveMode.oc,
      tanks: d.tanks,
      gasSwitches: d.switches,
      tankPressures: d.tankPressures,
      startCns: 0,
      startOtu: 0,
      settings: const ScenarioSettings(),
      scenario: scenario,
    ),
  );
}

List<DiveProfilePoint> _profile() {
  final d = squareDive(depth: 40, bottomMinutes: 25);
  return [
    for (var i = 0; i < d.depths.length; i++)
      DiveProfilePoint(timestamp: d.timestamps[i], depth: d.depths[i]),
  ];
}

const _dived = CompareColumn(
  id: 'dived',
  kind: CompareLineKind.asDived,
  maxDepthMeters: 40,
  runtimeSeconds: 2400,
);

void main() {
  Future<void> pump(
    WidgetTester tester, {
    Dive? dive,
    LinkedPlanComparison? comparison,
    List<DiveScenario> scenarios = const [],
    double width = 420,
    CompareColumn dived = _dived,
    Future<LinkedPlanComparison?>? linkedLater,
    void Function()? onLabInputs,
    RecordEditController<Dive>? lockable,
    RecordCardFrameData? frame,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final shown =
        dive ??
        Dive(
          id: _diveId,
          diveNumber: 1,
          dateTime: DateTime.utc(2026),
          profile: _profile(),
        );
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          divePlanRepositoryProvider.overrideWithValue(
            _Plans(linked: 'plan-0'),
          ),
          divePlanSummariesProvider.overrideWith(
            (ref) async => const <domain.DivePlanSummary>[],
          ),
          diveProvider.overrideWith((ref, id) async => shown),
          diveProfileProvider.overrideWith((ref, id) async => shown.profile),
          divedColumnProvider.overrideWith((ref, id) async => dived),
          linkedPlanComparisonProvider.overrideWith(
            (ref, id) => linkedLater ?? Future.value(comparison),
          ),
          diveScenariosForDiveProvider.overrideWith(
            (ref, id) async => scenarios,
          ),
          whatIfLineProvider.overrideWith((ref, key) async {
            final scenario = scenarios.firstWhere(
              (s) => s.id == key.scenarioId,
            );
            return (
              outcome: _outcome(scenario),
              column: CompareColumn(
                id: scenario.id,
                kind: CompareLineKind.whatIf,
                title: scenario.name,
                maxDepthMeters: 40,
              ),
            );
          }),
          labRequestInputsProvider.overrideWith((ref, id) async {
            onLabInputs?.call();
            return null;
          }),
          labDefaultBranchProvider.overrideWith((ref, id) async => 0),
        ],
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: RecordCardFrameScope(
            data: frame,
            child: lockable == null
                ? const CompareSection(diveId: _diveId)
                : RecordEditScope<Dive>(
                    controller: lockable,
                    child: const CompareSection(diveId: _diveId),
                  ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder chip(String label) => find.widgetWithText(FilterChip, label);

  List<String> columnIds(WidgetTester tester) => [
    for (final column
        in tester.widget<CompareTable>(find.byType(CompareTable)).columns)
      column.id,
  ];

  testWidgets('a linked dive has a Planned chip and column', (tester) async {
    await pump(tester, comparison: _comparison());

    expect(chip('Planned'), findsOneWidget);
    expect(columnIds(tester), ['planned', 'dived']);
    // The plan's line is named as its chip is (#4215).
    expect(
      tester
          .widget<DiveProfileChart>(find.byType(DiveProfileChart))
          .overlays
          ?.where((o) => o.sourceId.startsWith('plan:'))
          .map((o) => o.name),
      ['Planned'],
    );
  });

  testWidgets('a plan with no schedule draws no line and has no column', (
    tester,
  ) async {
    final plan = _plan().copyWith(segments: const []);
    final outcome = const PlanEngine().compute(plan);
    await pump(
      tester,
      comparison: LinkedPlanComparison(
        plan: plan,
        outcome: outcome,
        overlay: buildPlannedOverlay(plan, outcome: outcome),
      ),
    );

    expect(columnIds(tester), ['dived']);
    expect(
      tester.widget<DiveProfileChart>(find.byType(DiveProfileChart)).overlays,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dive with no link has no Planned chip', (tester) async {
    await pump(tester, scenarios: [_scenario('s1', 'Slower', DateTime(2026))]);

    expect(chip('Planned'), findsNothing);
    expect(columnIds(tester), ['dived', 's1']);
  });

  testWidgets('opens with Planned, As dived and the newest what-if', (
    tester,
  ) async {
    await pump(
      tester,
      comparison: _comparison(),
      scenarios: [
        _scenario('new', 'Newest', DateTime(2026, 2)),
        _scenario('old', 'Oldest', DateTime(2026, 1)),
      ],
    );

    expect(columnIds(tester), ['planned', 'dived', 'new']);
  });

  testWidgets('a chip toggles its column and its line', (tester) async {
    await pump(
      tester,
      comparison: _comparison(),
      scenarios: [
        _scenario('new', 'Newest', DateTime(2026, 2)),
        _scenario('old', 'Oldest', DateTime(2026, 1)),
      ],
    );
    int overlays() =>
        tester
            .widget<DiveProfileChart>(find.byType(DiveProfileChart))
            .overlays
            ?.length ??
        0;
    expect(overlays(), 2);

    await tester.tap(chip('Oldest'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(columnIds(tester), ['planned', 'dived', 'new', 'old']);
    expect(overlays(), 3);

    await tester.tap(chip('Planned'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(columnIds(tester), ['dived', 'new', 'old']);
    expect(overlays(), 2);
  });

  testWidgets('As dived cannot be turned off and does not look disabled', (
    tester,
  ) async {
    await pump(tester, comparison: _comparison());

    await tester.tap(chip('As dived'), warnIfMissed: false);
    await tester.pump();

    expect(columnIds(tester), contains('dived'));
    final asDived = tester.widget<FilterChip>(chip('As dived'));
    expect(asDived.selected, isTrue);
    expect(asDived.isEnabled, isTrue);
  });

  testWidgets('the read-only chart has no zoom controls', (tester) async {
    await pump(tester, comparison: _comparison());

    expect(find.byType(DiveProfileChart), findsOneWidget);
    expect(find.byType(ChartZoomControls), findsNothing);
  });

  // A plan is linked in the open card (issue #4527): the read card offers
  // only a what-if.
  testWidgets('the empty state offers a what-if and no Link', (tester) async {
    await pump(tester);

    expect(find.text('Nothing to compare yet'), findsOneWidget);
    expect(find.text('Ask a what-if'), findsOneWidget);
    expect(find.text('Link a plan'), findsNothing);
    expect(find.byType(CompareTable), findsNothing);
  });

  testWidgets('the empty state waits until the link has loaded', (
    tester,
  ) async {
    final link = Completer<LinkedPlanComparison?>();
    await pump(tester, linkedLater: link.future);

    expect(find.text('Nothing to compare yet'), findsNothing);
    expect(find.text('Compare'), findsOneWidget);

    link.complete(_comparison());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(chip('Planned'), findsOneWidget);
  });

  testWidgets('a dive with nothing saved assembles no lab inputs', (
    tester,
  ) async {
    var assembled = false;
    await pump(tester, onLabInputs: () => assembled = true);

    expect(find.text('Nothing to compare yet'), findsOneWidget);
    expect(assembled, isFalse);
  });

  testWidgets('a dive with what-ifs and no plan offers no Link', (
    tester,
  ) async {
    await pump(tester, scenarios: [_scenario('s1', 'Slower', DateTime(2026))]);

    expect(find.text('Nothing to compare yet'), findsNothing);
    expect(find.text('Link a plan'), findsNothing);
  });

  testWidgets('Ask a what-if opens the Compare page', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Ask a what-if'));
    await tester.pumpAndSettle();

    expect(find.byType(DiveLabPage), findsOneWidget);
  });

  testWidgets('a linked dive that cannot branch has no what-if controls', (
    tester,
  ) async {
    await pump(
      tester,
      dive: Dive(id: _diveId, diveNumber: 1, dateTime: DateTime.utc(2026)),
      comparison: _comparison(),
    );

    expect(chip('Planned'), findsOneWidget);
    expect(find.text('What if'), findsNothing);
    expect(find.byType(DiveProfileChart), findsNothing);
    expect(find.byType(CompareTable), findsOneWidget);
  });

  testWidgets('a planned dive reads Waiting for the dive and nothing else', (
    tester,
  ) async {
    await pump(
      tester,
      dive: Dive(
        id: _diveId,
        dateTime: DateTime.utc(2026),
        isPlanned: true,
        profile: _profile(),
      ),
      comparison: _comparison(),
    );

    expect(find.text('Waiting for the dive'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(CompareTable), findsNothing);
    expect(find.text('Ask a what-if'), findsNothing);
    expect(find.text('Link a plan'), findsNothing);
  });

  testWidgets('tapping the title opens the Compare page', (tester) async {
    await pump(tester, comparison: _comparison());

    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();

    expect(find.byType(DiveLabPage), findsOneWidget);
  });

  testWidgets('tapping the chart opens the Compare page', (tester) async {
    await pump(tester, comparison: _comparison());

    await tester.tap(find.byKey(const ValueKey('compareChart')));
    await tester.pumpAndSettle();

    expect(find.byType(DiveLabPage), findsOneWidget);
  });

  testWidgets('the chart marks where the dive ran out of NDL', (tester) async {
    await pump(
      tester,
      comparison: _comparison(),
      dived: const CompareColumn(
        id: 'dived',
        kind: CompareLineKind.asDived,
        decoStartSeconds: 840,
      ),
    );
    expect(
      tester
          .widget<DiveProfileChart>(find.byType(DiveProfileChart))
          .highlightedTimestamp,
      840,
    );
  });

  testWidgets('the table sits beside the chart when there is room', (
    tester,
  ) async {
    await pump(tester, comparison: _comparison(), width: 1000);

    final chart = tester.getRect(find.byKey(const ValueKey('compareChart')));
    final table = tester.getRect(find.byType(CompareTable));
    expect(table.left, greaterThanOrEqualTo(chart.right));
    expect(table.top, lessThan(chart.bottom));
  });

  group('live', () {
    late db.AppDatabase database;
    late DivePlanRepository repository;

    setUp(() async {
      database = await setUpTestDatabase();
      repository = DivePlanRepository();
    });
    tearDown(tearDownTestDatabase);

    Future<void> pumpLive(WidgetTester tester) async {
      await tester.runAsync(() async {
        await database
            .into(database.dives)
            .insert(
              const db.DivesCompanion(
                id: Value(_diveId),
                diveDateTime: Value(1000),
                createdAt: Value(1000),
                updatedAt: Value(1000),
              ),
            );
        await repository.savePlan(_plan().copyWith(linkedDiveId: _diveId));
      });
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            diveProvider.overrideWith(
              (ref, id) async =>
                  Dive(id: _diveId, dateTime: DateTime.utc(2026)),
            ),
            divedColumnProvider.overrideWith((ref, id) async => _dived),
            diveScenariosForDiveProvider.overrideWith(
              (ref, id) async => const <DiveScenario>[],
            ),
          ],
          locale: const Locale('en'),
          child: const SingleChildScrollView(
            child: CompareSection(diveId: _diveId),
          ),
        ),
      );
      await pumpUntilRealAsync(
        tester,
        () => chip('Planned').evaluate().isNotEmpty,
      );
    }

    testWidgets('a what-if header opens that what-if', (tester) async {
      await pump(
        tester,
        scenarios: [_scenario('s1', 'Slower', DateTime(2026))],
      );

      await tester.tap(
        find.descendant(
          of: find.byType(CompareTable),
          matching: find.text('Slower'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<DiveLabPage>(find.byType(DiveLabPage)).scenarioId,
        's1',
      );
    });

    testWidgets('Planned leaves when the plan is deleted', (tester) async {
      await pumpLive(tester);
      expect(chip('Planned'), findsOneWidget);

      await tester.runAsync(() => repository.deletePlan('plan-1'));

      await pumpUntilRealAsync(
        tester,
        () => chip('Planned').evaluate().isEmpty,
      );
    });

    testWidgets('Planned leaves when the link is cleared', (tester) async {
      await pumpLive(tester);
      expect(chip('Planned'), findsOneWidget);

      await tester.runAsync(() => repository.unlinkPlan('plan-1'));

      await pumpUntilRealAsync(
        tester,
        () => chip('Planned').evaluate().isEmpty,
      );
    });
  });

  testWidgets('header info icon opens a sheet, not the Dive Lab', (
    tester,
  ) async {
    await pump(tester, comparison: _comparison());

    await tester.tap(find.byType(InfoButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('Surface GF'), findsWidgets);
    expect(find.textContaining('NDL (no-decompression limit)'), findsOneWidget);
  });

  // Issue #5242: the info icon sits in the card's corner while it ends the
  // header; with the pencil after it, it keeps its full slot, so the two
  // stay apart.
  group('the header info icon', () {
    double infoSlotWidth(WidgetTester tester) =>
        tester.getSize(find.byType(HeaderInfoButton)).width;

    testWidgets('ends the row while the dive is locked', (tester) async {
      await pump(tester, comparison: _comparison());

      expect(
        tester.widget<HeaderInfoButton>(find.byType(HeaderInfoButton)).flushEnd,
        isTrue,
      );
      final card = tester.getRect(find.byType(Card));
      final icon = tester.getRect(find.byIcon(Icons.info_outline));
      expect(card.right - icon.right, closeTo(16 + 4, 0.5));
    });

    testWidgets('keeps its full slot before the pencil', (tester) async {
      await pump(
        tester,
        comparison: _comparison(),
        frame: RecordCardFrameData(
          isOpen: false,
          isChanged: false,
          onOpen: () {},
          onDone: () {},
        ),
      );

      expect(find.byType(RecordPencilIcon), findsOneWidget);
      expect(infoSlotWidth(tester), InfoButton.buttonSize);
    });
  });

  testWidgets('locked under the dive page, no Link; Ask a what-if stays', (
    tester,
  ) async {
    final controller = RecordEditController<Dive>(onSave: (_) async {});
    addTearDown(controller.dispose);
    await pump(tester, lockable: controller);

    expect(find.text('Link a plan'), findsNothing);
    expect(find.text('Ask a what-if'), findsOneWidget);
  });

  group('a plan link held in a sitting (issue #4527)', () {
    Future<RecordEditController<Dive>> heldTo(String? planId) async {
      final controller = RecordEditController<Dive>(onSave: (_) async {})
        ..unlock(Dive(id: _diveId, dateTime: DateTime.utc(2026)));
      addTearDown(controller.dispose);
      final session = controller.session!;
      final container = ProviderContainer(
        overrides: [
          divePlanRepositoryProvider.overrideWithValue(
            _Plans(linked: 'plan-0'),
          ),
        ],
      );
      addTearDown(container.dispose);
      loadDivePlanLink(session, container.read);
      await session.settled();
      setPlanLink(session, planId);
      return controller;
    }

    testWidgets('linked: the closed card names the plan Save links, not the '
        'stored comparison', (tester) async {
      final controller = await tester.runAsync(() => heldTo('plan-1'));
      await pump(tester, comparison: _comparison(), lockable: controller);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      expect(find.text('Reef plan is linked at Save.'), findsOneWidget);
      expect(find.byType(CompareTable), findsNothing);
    });

    testWidgets('unlinked: the closed card says so', (tester) async {
      final controller = await tester.runAsync(() => heldTo(null));
      await pump(tester, comparison: _comparison(), lockable: controller);

      expect(find.text('The plan is unlinked at Save.'), findsOneWidget);
      expect(find.byType(CompareTable), findsNothing);
    });
  });
}

class _Plans extends DivePlanRepository {
  _Plans({required this.linked});

  final String linked;

  @override
  Future<domain.DivePlan?> getPlanByLinkedDiveId(String diveId) async =>
      _plan(linked, 'Old plan');

  @override
  Future<domain.DivePlan?> getPlan(String id) async =>
      _plan(id, id == 'plan-1' ? 'Reef plan' : 'Old plan');

  domain.DivePlan _plan(String id, String name) => domain.DivePlan(
    id: id,
    name: name,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
}
