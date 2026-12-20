import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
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

/// What the planner's editor holds before a fresh start.
enum Held {
  /// A saved plan, opened and unchanged.
  saved,

  /// A saved plan with changes not saved yet.
  edited,

  /// A plan handed over clean (the dive lab, a replan), never saved.
  handedOver,

  /// A saved series of two dives showing its first, unchanged, while its
  /// second has changes not saved yet.
  seriesOtherDiveEdited,

  /// A blank plan.
  blank,
}

/// Opening the planner as a fresh start (the Planning hub's Dive Planner
/// row, its nav shortcut) begins a blank plan unless the one the editor
/// holds exists nowhere else (issue #5872).
void main() {
  late ProviderContainer c;

  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  /// A home page with a button pushing the planner as a fresh start, with
  /// [held] in the editor.
  Future<void> pumpHome(WidgetTester tester, Held held) async {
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
    final editor = c.read(divePlanNotifierProvider.notifier);
    final plan = seriesDiveState(id: 'held').copyWith(name: 'The held plan');
    switch (held) {
      case Held.saved || Held.edited:
        await tester.runAsync(() async {
          await DivePlanRepository().savePlan(divePlanFromState(plan));
          await openSavedPlan(c, 'held');
        });
        if (held == Held.edited) {
          editor.loadPlan(
            c.read(divePlanNotifierProvider).copyWith(isDirty: true),
          );
        }
      case Held.seriesOtherDiveEdited:
        await tester.runAsync(() async {
          await DivePlanSeriesRepository(
            plans: DivePlanRepository(),
          ).saveSeries(
            StoredSeries(
              id: 's1',
              name: 'Reef day',
              dives: [
                StoredSeriesDive(plan: divePlanFromState(plan)),
                StoredSeriesDive(
                  plan: divePlanFromState(
                    seriesDiveState(
                      id: 'second',
                      surfaceInterval: const Duration(hours: 2),
                    ),
                  ),
                ),
              ],
            ),
          );
          await openSavedPlan(c, 'held');
        });
        final seriesNotifier = c.read(planSeriesNotifierProvider.notifier);
        seriesNotifier.select(1);
        editor.updateName('Edited second dive');
        seriesNotifier.select(0);
      case Held.handedOver:
        editor.loadPlan(plan);
      case Held.blank:
        editor.newPlan();
    }
    await tester.pump();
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
      await pumpHome(tester, Held.saved);
      expect(c.read(divePlanNotifierProvider).id, 'held');

      expect(startNewPlanUnlessUnsaved(c.read), isTrue);

      final plan = c.read(divePlanNotifierProvider);
      expect(plan.id, isNot('held'));
      expect(plan.segments, isEmpty);
      expect(plan.isDirty, isFalse);
    });

    testWidgets('a saved plan with unsaved changes stays', (tester) async {
      await pumpHome(tester, Held.edited);

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);
      expect(c.read(divePlanNotifierProvider).id, 'held');
    });

    testWidgets('an unsaved edit on another dive of the series keeps the '
        'series', (tester) async {
      await pumpHome(tester, Held.seriesOtherDiveEdited);
      expect(c.read(divePlanNotifierProvider).id, 'held');
      expect(c.read(divePlanNotifierProvider).isDirty, isFalse);
      expect(c.read(planSeriesDirtyProvider), isTrue);

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);
      expect(c.read(divePlanNotifierProvider).id, 'held');
    });

    testWidgets('a handed-over plan that was never saved stays', (
      tester,
    ) async {
      await pumpHome(tester, Held.handedOver);
      expect(c.read(planSeriesDirtyProvider), isFalse);

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);
      expect(c.read(divePlanNotifierProvider).id, 'held');
    });

    testWidgets('a saved plan still to offer deleting the log entries of '
        'removed dives stays', (tester) async {
      await pumpHome(tester, Held.saved);
      c.read(removedLinkedDiveIdsProvider.notifier).state = {'logged-dive'};
      expect(c.read(planSeriesDirtyProvider), isFalse);

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);
      expect(c.read(divePlanNotifierProvider).id, 'held');
    });

    testWidgets('a blank plan starts over blank', (tester) async {
      await pumpHome(tester, Held.blank);

      expect(startNewPlanUnlessUnsaved(c.read), isTrue);
      expect(c.read(divePlanNotifierProvider).segments, isEmpty);
    });
  });

  group('PlanCanvasPage(startFresh: true)', () {
    testWidgets('opens on a blank plan when the held one is saved', (
      tester,
    ) async {
      await pumpHome(tester, Held.saved);
      await open(tester);

      expect(find.byType(PlanCanvasPage), findsOneWidget);
      expect(c.read(divePlanNotifierProvider).id, isNot('held'));
      expect(find.text('The held plan'), findsNothing);
    });

    testWidgets('keeps a plan with unsaved changes', (tester) async {
      await pumpHome(tester, Held.edited);
      await open(tester);

      expect(c.read(divePlanNotifierProvider).id, 'held');
      expect(find.text('The held plan'), findsOneWidget);
    });

    testWidgets('keeps a handed-over plan', (tester) async {
      await pumpHome(tester, Held.handedOver);
      await open(tester);

      expect(c.read(divePlanNotifierProvider).id, 'held');
      expect(find.text('The held plan'), findsOneWidget);
    });
  });
}
