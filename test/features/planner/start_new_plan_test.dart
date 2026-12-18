import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/start_new_plan.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_database.dart';
import 'series/series_fixtures.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Opening the planner as a fresh start (the Planning hub's Dive Planner
/// row, its nav shortcut) begins a blank plan unless the one the editor
/// holds has unsaved changes (issue #5872).
void main() {
  late ProviderContainer c;

  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  /// A home page with a button pushing the planner as a fresh start, with
  /// [held] loaded in the editor.
  Future<void> pumpHome(WidgetTester tester, {required bool unsaved}) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        router: GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              builder: (context, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => context.push('/fresh'),
                  child: const Text('open'),
                ),
              ),
            ),
            GoRoute(
              path: '/fresh',
              builder: (_, _) => const PlanCanvasPage(startFresh: true),
            ),
          ],
        ),
      ),
    );
    c = ProviderScope.containerOf(tester.element(find.text('open')));
    c.read(planSeriesNotifierProvider);
    c
        .read(divePlanNotifierProvider.notifier)
        .loadPlan(
          seriesDiveState(
            id: 'held',
          ).copyWith(name: 'The held plan', isDirty: unsaved),
        );
    await tester.pump();
    expect(c.read(planSeriesDirtyProvider), unsaved);
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  group('startNewPlanUnlessUnsaved', () {
    testWidgets('a saved, unchanged plan gives way to a blank one', (
      tester,
    ) async {
      await pumpHome(tester, unsaved: false);

      expect(startNewPlanUnlessUnsaved(c.read), isTrue);

      final plan = c.read(divePlanNotifierProvider);
      expect(plan.id, isNot('held'));
      expect(plan.segments, isEmpty);
      expect(plan.isDirty, isFalse);
    });

    testWidgets('a plan with unsaved changes stays', (tester) async {
      await pumpHome(tester, unsaved: true);

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);

      final plan = c.read(divePlanNotifierProvider);
      expect(plan.id, 'held');
      expect(plan.name, 'The held plan');
    });
  });

  group('PlanCanvasPage(startFresh: true)', () {
    testWidgets('opens on a blank plan when the held one is saved', (
      tester,
    ) async {
      await pumpHome(tester, unsaved: false);
      await open(tester);

      expect(find.byType(PlanCanvasPage), findsOneWidget);
      expect(c.read(divePlanNotifierProvider).id, isNot('held'));
      expect(find.text('The held plan'), findsNothing);
    });

    testWidgets('keeps a plan with unsaved changes', (tester) async {
      await pumpHome(tester, unsaved: true);
      await open(tester);

      expect(c.read(divePlanNotifierProvider).id, 'held');
      expect(find.text('The held plan'), findsOneWidget);
    });
  });
}
