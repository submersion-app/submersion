import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planning/presentation/pages/planning_page.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_summary_widget.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/features/safety/presentation/providers/flight_window_providers.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  // Pre-accepted: these tests exercise hub navigation, not the planning
  // disclaimer dialog (issue #3120), and the dialog's modal barrier would
  // otherwise block every tap on the tools underneath it.
  _TestSettingsNotifier()
    : super(const AppSettings(hasAcceptedPlanningDisclaimer: true));

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // The unit converter remembers its category in preferences, which the app
  // initializes at startup; its pane reads them.
  late SharedPreferences prefs;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('PlanningTool routes', () {
    test('a tool routes under the hub by default', () {
      const tool = PlanningTool(
        id: 'deco-calculator',
        icon: Icons.calculate,
        color: Color(0xFF000000),
        title: 'Deco Calculator',
        subtitle: 'NDL and deco stops',
      );

      expect(tool.route, '/planning/deco-calculator');
    });

    // Gas Calculators owns a second level of tools, so its calculators have
    // to route under it rather than under the hub.
    test('a nested tool routes under its own prefix', () {
      const tool = PlanningTool(
        id: 'mod',
        icon: Icons.arrow_downward,
        color: Color(0xFF000000),
        title: 'MOD',
        subtitle: 'Deepest safe depth for a mix',
        routePrefix: '/planning/gas-calculators',
      );

      expect(tool.route, '/planning/gas-calculators/mod');
    });
  });

  testWidgets('hub leads with New plan and recent saved plans', (tester) async {
    final summaries = [
      DivePlanSummary(
        id: 'p1',
        name: 'Reef 30m',
        updatedAt: DateTime(2026, 7, 4),
        maxDepth: 30.0,
        runtimeSeconds: 45 * 60,
        ttsSeconds: 300,
        mode: PlanMode.oc,
      ),
      DivePlanSummary(
        id: 'p2',
        name: 'Wreck 50m',
        updatedAt: DateTime(2026, 7, 3),
        maxDepth: 50.0,
        runtimeSeconds: 80 * 60,
        ttsSeconds: 2400,
        mode: PlanMode.ccr,
      ),
    ];

    await tester.pumpWidget(
      testApp(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          divePlanSummariesProvider.overrideWith((ref) async => summaries),
        ],
        locale: const Locale('en'),
        child: const PlanningPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dive Planner'), findsOneWidget);
    expect(find.text('Create multi-level dive plans'), findsOneWidget);
    // The narrow window has no detail pane for the full saved-plans list, so
    // its own row (with the same 3-plan preview) is the entry point to it.
    expect(find.text('Saved plans'), findsOneWidget);
    expect(find.text('Reef 30m'), findsOneWidget);
    expect(find.text('Wreck 50m'), findsOneWidget);
    expect(find.text('TOOLS'), findsOneWidget);
    // The calculators remain as tools.
    expect(find.text('Deco Calculator'), findsOneWidget);
  });

  group('hub navigation pushes sub-pages', () {
    // The hub's tools and saved plans are sub-pages: they must push, not go,
    // so the Android system back button pops back to the hub (#647).
    Future<GoRouter> pumpHub(WidgetTester tester) async {
      final router = GoRouter(
        initialLocation: '/planning',
        routes: [
          GoRoute(
            path: '/planning',
            builder: (_, _) => const PlanningPage(),
            routes: [
              GoRoute(
                path: 'deco-calculator',
                builder: (_, _) => const Text('deco calculator page'),
              ),
              GoRoute(
                path: 'dive-planner/:planId',
                builder: (context, state) =>
                    Text('plan:${state.pathParameters['planId']}'),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: const Locale('en'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            divePlanSummariesProvider.overrideWith(
              (ref) async => [
                DivePlanSummary(
                  id: 'p1',
                  name: 'Reef 30m',
                  updatedAt: DateTime(2026, 7, 4),
                  maxDepth: 30.0,
                  runtimeSeconds: 45 * 60,
                  ttsSeconds: 300,
                  mode: PlanMode.oc,
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('tapping a tool pushes it over the hub', (tester) async {
      final router = await pumpHub(tester);

      await tester.tap(find.text('Deco Calculator'));
      await tester.pumpAndSettle();

      expect(find.text('deco calculator page'), findsOneWidget);
      expect(router.routerDelegate.canPop(), isTrue);
    });

    testWidgets('tapping a saved plan pushes it over the hub', (tester) async {
      final router = await pumpHub(tester);

      await tester.tap(find.text('Reef 30m'));
      await tester.pumpAndSettle();

      expect(find.text('plan:p1'), findsOneWidget);
      expect(router.routerDelegate.canPop(), isTrue);
    });
  });

  // On desktop the calculators open beside the hub instead of covering it, so
  // the tool list stays reachable. The dive planner is the exception: it has
  // its own three-pane layout and still needs the whole window.
  group('desktop split view', () {
    Future<GoRouter> pumpWide(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/planning',
        routes: [
          GoRoute(
            path: '/planning',
            builder: (_, _) => const PlanningPage(),
            routes: [
              GoRoute(
                path: 'dive-planner',
                builder: (_, _) => const Text('dive planner page'),
              ),
              GoRoute(
                path: 'gas-calculators',
                builder: (_, _) => const Text('gas calculators page'),
              ),
              GoRoute(
                path: 'trim-calculator',
                builder: (_, _) => const Text('trim calculator page'),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: const Locale('en'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            divePlanSummariesProvider.overrideWith(
              (ref) async => <DivePlanSummary>[],
            ),
            // The no-fly pane reaches a repository and a trip lookup, neither
            // of which exists in a widget test.
            noFlyStatusProvider.overrideWith((ref) async => null),
            activeTripFlightWindowProvider.overrideWith((ref) async => null),
            // The Weight Calculator's rig is the active diver's, whose id is
            // kept in preferences a widget test does not have.
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('shows the summary pane before a tool is chosen', (
      tester,
    ) async {
      await pumpWide(tester);

      expect(find.text('Select a tool to get started'), findsOneWidget);
      expect(find.text('SAVED PLANS'), findsOneWidget);
      // Genuinely no plans in this fixture, so the empty state is accurate.
      expect(find.text('No saved plans yet'), findsOneWidget);
      // The detail pane already covers this, so the hub's own row for it
      // would only duplicate that content in split view.
      expect(find.text('Saved plans'), findsNothing);
    });

    // "No saved plans yet" is a claim about the data. Asserting it before the
    // query has answered tells a diver with a full plan library that they
    // have none, which is worse than showing nothing for a frame.
    testWidgets('does not claim "no plans" while the query is in flight', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/planning',
        routes: [
          GoRoute(path: '/planning', builder: (_, _) => const PlanningPage()),
        ],
      );
      addTearDown(router.dispose);

      final gate = Completer<List<DivePlanSummary>>();
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: const Locale('en'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            divePlanSummariesProvider.overrideWith((ref) => gate.future),
          ],
        ),
      );
      await tester.pump();

      expect(find.text('No saved plans yet'), findsNothing);

      gate.complete([
        DivePlanSummary(
          id: 'p1',
          name: 'Reef 30m',
          updatedAt: DateTime(2026, 7, 4),
          maxDepth: 30.0,
          runtimeSeconds: 45 * 60,
          ttsSeconds: 300,
          mode: PlanMode.oc,
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('No saved plans yet'), findsNothing);
      // The hub lists the three most recent plans and the summary pane lists
      // the full set, so an overlapping plan legitimately renders in both.
      expect(
        find.descendant(
          of: find.byType(PlanningSummaryWidget),
          matching: find.text('Reef 30m'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a tool opens beside the list, not over it', (tester) async {
      await pumpWide(tester);

      await tester.tap(find.text('Deco Calculator'));
      await tester.pumpAndSettle();

      // The calculator is in the pane...
      expect(find.text('Dive Parameters'), findsOneWidget);
      // ...and the hub list is still there beside it.
      expect(find.text('Surface Interval'), findsWidgets);
      expect(find.text('Dive Planner'), findsWidgets);
    });

    testWidgets('the chosen tool rides in the URL', (tester) async {
      final router = await pumpWide(tester);

      await tester.tap(find.text('Deco Calculator'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.uri.queryParameters['tool'],
        'deco-calculator',
      );
    });

    // Every tool id in the hub must resolve to its own pane. The ids come
    // from the URL, so a typo in the switch would silently strand a
    // deep-linked tool on the summary instead.
    testWidgets('every tool id resolves to its own pane', (tester) async {
      const expected = {
        'deco-calculator': 'Deco Calculator',
        // Gas Calculators is absent on purpose: it is a full-page push now,
        // so ?tool=gas-calculators has no pane to resolve to.
        'weight-calculator': 'Weight Calculator',
        'surface-interval': 'Surface Interval',
        'no-fly': 'Flying after diving',
        'unit-converter': 'Unit converter',
      };

      for (final entry in expected.entries) {
        final router = await pumpWide(tester);
        router.go('/planning?tool=${entry.key}');
        // Bounded pumps, not pumpAndSettle: the weight planner shows an
        // indefinite CircularProgressIndicator until its prediction resolves,
        // and an indefinite animation never lets pumpAndSettle return.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.descendant(
            of: find.byType(PlanningToolPane),
            matching: find.text(entry.value),
          ),
          findsOneWidget,
          reason: 'tool=${entry.key} did not open its pane',
        );
      }
    });

    testWidgets('an unknown tool id falls back to the summary', (tester) async {
      final router = await pumpWide(tester);
      router.go('/planning?tool=not-a-tool');
      await tester.pumpAndSettle();

      expect(find.byType(PlanningToolPane), findsNothing);
      expect(find.text('Select a tool to get started'), findsOneWidget);
    });

    testWidgets('the dive planner still takes the whole window', (
      tester,
    ) async {
      await pumpWide(tester);

      await tester.tap(find.text('Dive Planner'));
      await tester.pumpAndSettle();

      expect(find.text('dive planner page'), findsOneWidget);
      // The hub is covered, not split.
      expect(find.text('Deco Calculator'), findsNothing);
    });

    // The Trim Calculator is a workbench: two divers beside a panel, which
    // cannot be nested in what a 440px master pane leaves (issue #5249).
    testWidgets('the trim calculator takes the whole window', (tester) async {
      await pumpWide(tester);

      await tester.scrollUntilVisible(
        find.text('Trim Calculator'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Trim Calculator'));
      await tester.pumpAndSettle();

      expect(find.text('trim calculator page'), findsOneWidget);
      // The hub is covered, not split.
      expect(find.text('Deco Calculator'), findsNothing);
    });

    testWidgets('the trim calculator has no pane to load in the split view', (
      tester,
    ) async {
      final router = await pumpWide(tester);
      router.go('/planning?tool=trim-calculator');
      await tester.pumpAndSettle();

      expect(find.byType(PlanningToolPane), findsNothing);
      expect(find.text('Select a tool to get started'), findsOneWidget);
    });

    // Gas Calculators is the second full-page tool. It has six calculators of
    // its own and renders them as a split view, which cannot be nested inside
    // what is left of the window beside a 440px master pane.
    testWidgets('gas calculators takes the whole window', (tester) async {
      await pumpWide(tester);

      await tester.tap(find.text('Gas Calculators'));
      await tester.pumpAndSettle();

      expect(find.text('gas calculators page'), findsOneWidget);
      expect(find.text('Deco Calculator'), findsNothing);
    });

    // A tool that hosts its own split view has to be entered with go(), not
    // push(). Its MasterDetailScaffold selects with go(), and go() rebuilds
    // the stack from the declarative route match; arriving on an imperative
    // push leaves the route carrying a generated page key, so the first
    // selection swaps the key and Flutter animates the whole page in again.
    testWidgets('a split-view tool is entered declaratively', (tester) async {
      final router = await pumpWide(tester);

      await tester.tap(find.text('Gas Calculators'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '/planning/gas-calculators',
      );
      expect(
        router.routerDelegate.currentConfiguration.last.pageKey,
        const ValueKey('/planning/gas-calculators'),
      );
    });

    // go() on a nested child route still leaves the hub on the stack, so the
    // tool stays poppable. This is what makes the declarative entry safe.
    testWidgets('a split-view tool stays poppable', (tester) async {
      final router = await pumpWide(tester);

      await tester.tap(find.text('Gas Calculators'));
      await tester.pumpAndSettle();

      expect(router.routerDelegate.currentConfiguration.matches.length, 2);
    });

    // The dive planner keeps the push. It drives no URL of its own after
    // arrival, so it has nothing to re-key, and #647 wants it poppable.
    testWidgets('the dive planner is still entered with a push', (
      tester,
    ) async {
      final router = await pumpWide(tester);

      await tester.tap(find.text('Dive Planner'));
      await tester.pumpAndSettle();

      // An imperative push does not move currentConfiguration.uri.
      expect(router.routerDelegate.currentConfiguration.uri.path, '/planning');
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/planning/dive-planner',
      );
    });
  });

  test('deco calculator environment defaults to legacy standard water', () {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);

    final ndlAtSea = container.read(calcDecoStatusProvider).ndlSeconds;

    // Altitude shortens the NDL at the same depth/time/gas.
    container.read(calcAltitudeProvider.notifier).state = 2500.0;
    final ndlAtAltitude = container.read(calcDecoStatusProvider).ndlSeconds;
    expect(ndlAtAltitude, lessThan(ndlAtSea));
  });
}
