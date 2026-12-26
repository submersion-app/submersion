import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_issue_grouping.dart';
import 'package:submersion/features/planner/presentation/panes/plan_results_pane.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_headline_figures.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_chart_readouts.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_summary.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_status_chips.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

const _air = GasMix(o2: 21);
final _l10n = AppLocalizationsEn();

/// A CCR dive on air diluent at [depth] for 25 minutes, bailing out to
/// [bailout].
domain.DivePlan _plan({double depth = 40, GasMix bailout = _air}) =>
    domain.DivePlan(
      id: 'figures',
      name: 'Figures',
      mode: domain.PlanMode.ccr,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      gfLow: 30,
      gfHigh: 70,
      tanks: [
        const DiveTank(
          id: 'dil',
          volume: 3,
          startPressure: 200,
          gasMix: _air,
          role: TankRole.diluent,
        ),
        DiveTank(
          id: 'bo',
          volume: 11.1,
          startPressure: 207,
          gasMix: bailout,
          role: TankRole.bailout,
        ),
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: depth,
          ratePerMinute: 18,
          tankId: 'dil',
          gasMix: _air,
          order: 0,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: depth,
          durationMinutes: 25,
          tankId: 'dil',
          gasMix: _air,
          order: 1,
        ),
      ],
    );

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget child, {
  domain.DivePlan? plan,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        ...plannerResultsInline(),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ...overrides,
      ],
      child: Scaffold(body: child),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byWidget(child)),
  );
  loadPlan(container, plan ?? _plan());
  container.read(chartDisplayModeProvider.notifier).state =
      ChartDisplayMode.bailout;
  await tester.pumpAndSettle();
  return container;
}

/// A figure in the runtime table's whole minutes (#5038).
String _minutes(int minutes) => '$minutes′';

Widget get _readouts => Stack(
  children: [
    const Positioned.fill(child: ColoredBox(color: Colors.black12)),
    PlanChartReadouts(onIssuesTap: () {}),
  ],
);

void main() {
  testWidgets("the phone readouts show the bailout's figures", (tester) async {
    final container = await _mount(tester, _readouts);

    final figures = container.read(planHeadlineFiguresProvider);
    expect(figures.isBailout, isTrue);
    expect(find.text('Runtime'), findsOneWidget);
    expect(find.text('Bailout runtime'), findsNothing);
    expect(find.text(_minutes(figures.runtimeMinutes)), findsOneWidget);
    expect(find.text(_minutes(figures.ttsMinutes)), findsOneWidget);
    expect(find.text(_minutes(figures.decoMinutes)), findsOneWidget);
    expect(
      find.text(
        _l10n.plannerCanvas_chip_cns(figures.cnsEnd.toStringAsFixed(0)),
      ),
      findsOneWidget,
    );
    final issues = container.read(activePlanOutcomeProvider).issues;
    expect(
      find.text(
        _l10n.plannerCanvas_chip_issues(groupPlanIssues(issues).length),
      ),
      findsOneWidget,
    );
  });

  testWidgets("the desktop chips show the bailout's figures", (tester) async {
    final container = await _mount(tester, PlanStatusChips(onIssuesTap: () {}));

    final figures = container.read(planHeadlineFiguresProvider);
    PlanChip chip(String label) => tester.widget<PlanChip>(
      find.byWidgetPredicate((w) => w is PlanChip && w.label == label),
    );
    expect(chip('Runtime').value, _minutes(figures.runtimeMinutes));
    expect(chip('TTS').value, _minutes(figures.ttsMinutes));
    expect(chip('DECO').value, _minutes(figures.decoMinutes));
    expect(
      find.text(
        _l10n.plannerCanvas_chip_cns(figures.cnsEnd.toStringAsFixed(0)),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the Bailout section names the gradient factors it was '
      'calculated at (#5924)', (tester) async {
    final container = await _mount(
      tester,
      PlanResultsPane(controller: ScrollController()),
    );
    expect(find.text('Calculated at GF 30/70'), findsOneWidget);
    final before = container.read(planHeadlineFiguresProvider).ttsSeconds;

    container
        .read(divePlanNotifierProvider.notifier)
        .updateBailoutGradientFactors(100, 100);
    await tester.pumpAndSettle();
    expect(find.text('Calculated at GF 100/100'), findsOneWidget);
    expect(
      container.read(planHeadlineFiguresProvider).ttsSeconds,
      lessThan(before!),
    );
  });

  testWidgets("the Results tiles show the bailout's figures", (tester) async {
    final container = await _mount(
      tester,
      PlanResultsPane(controller: ScrollController()),
    );

    final figures = container.read(planHeadlineFiguresProvider);
    String minutes(int minutes) => "$minutes'";
    Finder summaryText(String value) => find.descendant(
      of: find.byType(PlanResultsSummary),
      matching: find.text(value),
    );
    expect(summaryText(minutes(figures.runtimeMinutes)), findsOneWidget);
    expect(summaryText(minutes(figures.ttsMinutes)), findsOneWidget);
    expect(summaryText('${figures.cnsEnd.round()}%'), findsOneWidget);
    final issues = container.read(activePlanOutcomeProvider).issues;
    expect(summaryText('${groupPlanIssues(issues).length}'), findsOneWidget);
  });

  testWidgets("without a picture the figures stay the plan's", (tester) async {
    final container = await _mount(
      tester,
      _readouts,
      plan: _plan(depth: 30, bailout: const GasMix(o2: 50)),
    );

    expect(container.read(planChartBailoutProvider).gasGap, isNotNull);
    final figures = container.read(planHeadlineFiguresProvider);
    expect(figures.isBailout, isFalse);
    expect(find.text(_minutes(figures.runtimeMinutes)), findsOneWidget);
    expect(find.text('Runtime'), findsOneWidget);
  });

  Finder halfOpacityAbove(Finder child) => find.ancestor(
    of: child,
    matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.5),
  );

  testWidgets('fresh bailout figures are not dimmed', (tester) async {
    await _mount(tester, _readouts);

    expect(halfOpacityAbove(find.text('Runtime')), findsNothing);
    expect(halfOpacityAbove(find.text('TTS')), findsNothing);
  });

  testWidgets('stale bailout figures are dimmed on the desktop chips too', (
    tester,
  ) async {
    final picture = const BailoutSolver().solve(_plan())!;
    await _mount(
      tester,
      PlanStatusChips(onIssuesTap: () {}),
      overrides: [
        planChartBailoutProvider.overrideWith(
          (ref) => (
            picture: picture,
            status: PlanResultStatus.updating,
            gasGap: null,
          ),
        ),
      ],
    );

    expect(halfOpacityAbove(find.text('Runtime')), findsOneWidget);
    expect(halfOpacityAbove(find.text('TTS')), findsOneWidget);
    expect(halfOpacityAbove(find.textContaining('issue')), findsNothing);
  });

  testWidgets('stale bailout figures are dimmed', (tester) async {
    final picture = const BailoutSolver().solve(_plan())!;
    await _mount(
      tester,
      _readouts,
      overrides: [
        planChartBailoutProvider.overrideWith(
          (ref) => (
            picture: picture,
            status: PlanResultStatus.updating,
            gasGap: null,
          ),
        ),
      ],
    );

    final dimmed = find.ancestor(
      of: find.text('Runtime'),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.5),
    );
    expect(dimmed, findsOneWidget);
  });

  testWidgets('stale bailout summary figures are dimmed', (tester) async {
    const figures = PlanHeadlineFigures(
      runtimeSeconds: 3600,
      ndlSeconds: -1,
      owesDecompression: true,
      ttsSeconds: 120,
      decoSeconds: 0,
      cnsEnd: 10,
      runtimeMinutes: 60,
      ttsMinutes: 2,
      decoMinutes: 0,
      ndlMinutes: -1,
      isBailout: true,
      stale: true,
    );
    await _mount(
      tester,
      PlanResultsPane(controller: ScrollController()),
      overrides: [planHeadlineFiguresProvider.overrideWithValue(figures)],
    );

    expect(halfOpacityAbove(find.text("60'")), findsOneWidget);
    expect(halfOpacityAbove(find.text('10%')), findsOneWidget);
    expect(halfOpacityAbove(find.text('0')), findsNothing);
  });

  testWidgets('chips, readouts and tiles show the same runtime as the table', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      Column(
        children: [
          PlanStatusChips(onIssuesTap: () {}),
          SizedBox(height: 300, child: _readouts),
          Expanded(child: PlanResultsPane(controller: ScrollController())),
        ],
      ),
    );

    final figures = container.read(planHeadlineFiguresProvider);
    final picture = container.read(planChartBailoutProvider).picture!;
    final table = scheduleLines(picture.worstCaseRows).last.runtimeMinutes;
    expect(figures.runtimeMinutes, table);
    expect(
      tester
          .widget<PlanChip>(
            find.byWidgetPredicate(
              (w) => w is PlanChip && w.label == 'Runtime',
            ),
          )
          .value,
      '$table′',
    );
    expect(
      find.descendant(
        of: find.byType(PlanResultsSummary),
        matching: find.text("$table'"),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the NDL tile never reads below zero', (tester) async {
    // Deep in deco at the bottom but no computed stops (the diver's own
    // stops clear it): NDL is the -1 sentinel while nothing is owed.
    const figures = PlanHeadlineFigures(
      runtimeSeconds: 3600,
      ndlSeconds: -1,
      owesDecompression: false,
      ttsSeconds: 120,
      decoSeconds: 0,
      cnsEnd: 10,
      runtimeMinutes: 60,
      ttsMinutes: 2,
      decoMinutes: 0,
      ndlMinutes: -1,
    );
    await _mount(
      tester,
      PlanResultsPane(controller: ScrollController()),
      overrides: [planHeadlineFiguresProvider.overrideWithValue(figures)],
    );

    expect(
      find.descendant(
        of: find.byType(PlanResultsSummary),
        matching: find.text("0'"),
      ),
      findsOneWidget,
    );
  });
}
