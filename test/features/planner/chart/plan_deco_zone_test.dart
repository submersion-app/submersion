import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_series_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_deco_zone_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

/// Issue #5275: the deco zone on the planner's graph and in its results.
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier(super.settings);

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _on = AppSettings(defaultShowDecoZone: true);

Widget _app(Widget child, AppSettings settings) => testApp(
  locale: const Locale('en'),
  overrides: [
    ...plannerResultsInline(),
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
  ],
  child: child,
);

Future<ProviderContainer> _chart(
  WidgetTester tester, {
  AppSettings settings = _on,
  double depth = 45,
  int minutes = 25,
}) async {
  await tester.pumpWidget(
    _app(
      const SizedBox(width: 600, height: 400, child: PlanProfileChart()),
      settings,
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PlanProfileChart)),
  );
  container
      .read(divePlanNotifierProvider.notifier)
      .addSimplePlan(maxDepth: depth, bottomTimeMinutes: minutes);
  await tester.pumpAndSettle();
  return container;
}

PlanChartSeriesPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(const Key('planChartSeries'))).painter
        as PlanChartSeriesPainter;

domain.DivePlan _ccrPlan({GasMix bailout = const GasMix(o2: 21)}) =>
    domain.DivePlan(
      id: 'ccr',
      name: 'CCR',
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
          gasMix: GasMix(o2: 21),
          role: TankRole.diluent,
        ),
        DiveTank(
          id: 'bo',
          volume: 24,
          startPressure: 207,
          gasMix: bailout,
          role: TankRole.bailout,
        ),
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 40,
          ratePerMinute: 18,
          tankId: 'dil',
          gasMix: const GasMix(o2: 21),
          order: 0,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 40,
          durationMinutes: 25,
          tankId: 'dil',
          gasMix: const GasMix(o2: 21),
          order: 1,
        ),
      ],
    );

Future<void> _results(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  double depth = 45,
  domain.DivePlan? plan,
  double height = 600,
}) async {
  await tester.pumpWidget(
    _app(
      SizedBox(
        width: 500,
        height: height,
        child: PlanResultsSheet(controller: ScrollController()),
      ),
      settings,
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PlanResultsSheet)),
  );
  if (plan != null) {
    loadPlan(container, plan);
  } else {
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: depth, bottomTimeMinutes: 25);
  }
  await tester.pumpAndSettle();
}

void main() {
  group('the graph', () {
    testWidgets('the series carries the trace, clamped at the surface', (
      tester,
    ) async {
      final container = await _chart(tester);
      final series = container.read(planCanvasSeriesProvider);
      final outcome = container.read(planOutcomeProvider);

      expect(series.decoZone, hasLength(outcome.decoZoneTrace.length));
      expect(series.decoZone.every((p) => p.depth >= 0), isTrue);
      expect(series.decoZone.first.depth, 0);
      expect(
        series.decoZoneEntry!.depth,
        closeTo(outcome.decoZoneEntryMeters!, 1e-9),
      );
    });

    testWidgets('it is painted when the switch is on', (tester) async {
      final container = await _chart(tester);
      final painter = _painter(tester);
      expect(
        painter.decoZone,
        container.read(planCanvasSeriesProvider).decoZone,
      );
      expect(painter.decoZoneEntry, isNotNull);
    });

    testWidgets('it is not painted while the switch is off', (tester) async {
      await _chart(tester, settings: const AppSettings());
      expect(_painter(tester).decoZone, isEmpty);
      expect(_painter(tester).decoZoneEntry, isNull);
    });

    testWidgets('a no-deco plan has none', (tester) async {
      await _chart(tester, depth: 12);
      expect(_painter(tester).decoZone, isEmpty);
      expect(_painter(tester).decoZoneEntry, isNull);
    });

    testWidgets('a previewed contingency draws its own zone', (tester) async {
      const ghost = PlanCanvasSeries(
        profile: [CanvasPoint(0, 0), CanvasPoint(600, 40), CanvasPoint(900, 0)],
        ceiling: [],
        decoZone: [CanvasPoint(300, 10), CanvasPoint(900, 20)],
        decoZoneEntry: CanvasPoint(700, 25),
        gasSwitches: [],
        stopLabels: [],
        maxTimeSeconds: 900,
        maxDepth: 40,
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...plannerResultsInline(),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier(_on)),
            contingencyGhostSeriesProvider.overrideWithValue(ghost),
          ],
          child: const SizedBox(
            width: 600,
            height: 400,
            child: PlanProfileChart(),
          ),
        ),
      );
      ProviderScope.containerOf(tester.element(find.byType(PlanProfileChart)))
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
      await tester.pumpAndSettle();

      expect(_painter(tester).decoZone, ghost.decoZone);
      expect(_painter(tester).decoZoneEntry, ghost.decoZoneEntry);
    });

    testWidgets('the Bailout view draws the bailout own zone', (tester) async {
      final container = await _chart(tester);
      loadPlan(container, _ccrPlan());
      container.read(chartDisplayModeProvider.notifier).state =
          ChartDisplayMode.bailout;
      await tester.pumpAndSettle();

      final bailout = container.read(planChartBailoutProvider).picture!;
      expect(bailout.decoZoneTrace, isNotEmpty);
      expect(
        _painter(tester).decoZone.last.timeSeconds,
        bailout.decoZoneTrace.last.seconds,
      );
      expect(
        _painter(tester).decoZoneEntry!.depth,
        closeTo(bailout.decoZoneEntryMeters!, 1e-9),
      );
    });

    testWidgets('it keeps to a phone and a wide chart', (tester) async {
      for (final size in const [Size(320, 260), Size(1200, 700)]) {
        await tester.pumpWidget(
          _app(
            SizedBox(
              width: size.width,
              height: size.height,
              child: const PlanProfileChart(),
            ),
            _on,
          ),
        );
        ProviderScope.containerOf(tester.element(find.byType(PlanProfileChart)))
            .read(divePlanNotifierProvider.notifier)
            .addSimplePlan(maxDepth: 60, bottomTimeMinutes: 60);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  test('the line breaks where the zone is above the surface', () {
    const geometry = PlanChartGeometry(
      size: Size(500, 400),
      maxTimeSeconds: 600,
      maxDepthMeters: 30,
      depthUnitScale: 1,
    );
    expect(
      decoZonePath(geometry, const [
        CanvasPoint(0, 0),
        CanvasPoint(100, 5),
        CanvasPoint(200, 8),
        CanvasPoint(300, 0),
        CanvasPoint(400, 6),
        CanvasPoint(500, 4),
      ]).computeMetrics(),
      hasLength(2),
    );
  });

  group('the results', () {
    testWidgets('a deco plan says where it starts, switch or not', (
      tester,
    ) async {
      await _results(tester);
      expect(find.textContaining('Deco zone from'), findsOneWidget);
    });

    testWidgets("in the diver's depth unit", (tester) async {
      await _results(
        tester,
        settings: const AppSettings(depthUnit: DepthUnit.feet),
      );
      expect(
        find.textContaining(RegExp(r'^Deco zone from \d+ft$')),
        findsOneWidget,
      );
    });

    testWidgets('a no-deco plan says nothing', (tester) async {
      await _results(tester, depth: 12);
      expect(find.textContaining('Deco zone'), findsNothing);
    });

    testWidgets('a bailout says where its own starts', (tester) async {
      await _results(tester, plan: _ccrPlan());
      expect(find.textContaining('Deco zone from'), findsNWidgets(2));
    });

    testWidgets('the bailout info explains the figure it shows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _results(tester, plan: _ccrPlan(), height: 2800);
      final header = find.ancestor(
        of: find.text('BAILOUT (OPEN CIRCUIT)'),
        matching: find.byType(PlanSectionHeader),
      );
      await tester.tap(
        find.descendant(of: header, matching: find.byType(HeaderInfoButton)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('most loaded tissue', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('a bailout past its gas limit shows only the plan figure', (
      tester,
    ) async {
      await _results(tester, plan: _ccrPlan(bailout: const GasMix(o2: 50)));
      expect(find.textContaining('Deco zone from'), findsOneWidget);
    });
  });
}
