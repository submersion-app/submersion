import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
import 'package:submersion/features/planning/presentation/pages/planned_dives_page.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_summary_widget.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../../series/series_fixtures.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A repository whose delete of [failOn] fails, as a locked database does.
///
/// With [afterDelete] it fails only once the rows are gone, as a failing
/// sync tombstone write does.
class _FailingRepository extends DivePlanRepository {
  _FailingRepository({required this.failOn, this.afterDelete = false});

  final String failOn;
  final bool afterDelete;

  @override
  Future<void> deletePlan(String id) async {
    if (id != failOn) return super.deletePlan(id);
    if (afterDelete) await super.deletePlan(id);
    throw StateError('database is locked');
  }
}

/// A repository that runs [onDeleted] after each plan it deletes, inside
/// the delete's transaction: a stand-in for a write landing between two
/// rows of one bulk delete.
class _HookedRepository extends DivePlanRepository {
  _HookedRepository(this.onDeleted);

  final Future<void> Function(String id) onDeleted;

  @override
  Future<void> deletePlan(String id) async {
    await super.deletePlan(id);
    await onDeleted(id);
  }
}

/// A series repository that cannot open a series, as when one of its dives
/// fails to decode; deleting it needs no decoding and still works.
class _UnreadableSeriesRepository extends DivePlanSeriesRepository {
  _UnreadableSeriesRepository({super.plans});

  @override
  Future<StoredSeries?> getSeries(String id) async =>
      throw const FormatException('unknown segment type');
}

/// Saved plans can be selected and deleted like the app's other lists
/// (issue #5874): Select items on any width, Ctrl/Shift-click on desktop,
/// delete through the selection bar after a confirmation.
void main() {
  late DivePlanRepository plans;
  late DivePlanSeriesRepository series;

  setUp(() async {
    await setUpTestDatabase();
    plans = DivePlanRepository();
    series = DivePlanSeriesRepository(plans: plans);
  });

  tearDown(tearDownTestDatabase);

  /// Three single plans, newest first: Alpha, Bravo, Charlie.
  Future<void> seedPlans(WidgetTester tester) => tester.runAsync(() async {
    for (final (i, name) in ['Charlie', 'Bravo', 'Alpha'].indexed) {
      final state = seriesDiveState(id: name.toLowerCase());
      await plans.savePlan(
        divePlanFromState(
          state.copyWith(
            name: name,
            createdAt: DateTime(2026, 7, 1 + i),
            updatedAt: DateTime(2026, 7, 1 + i),
          ),
        ),
      );
    }
  });

  /// A saved series of two dives, 'Reef day'.
  Future<void> seedSeries(WidgetTester tester) => tester.runAsync(() async {
    await series.saveSeries(
      StoredSeries(
        id: 's1',
        name: 'Reef day',
        dives: [
          StoredSeriesDive(plan: divePlanFromState(seriesDiveState(id: 'a'))),
          StoredSeriesDive(
            plan: divePlanFromState(
              seriesDiveState(
                id: 'b',
                surfaceInterval: const Duration(hours: 2),
              ),
            ),
          ),
        ],
      ),
    );
  });

  List<dynamic> overrides() => [
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    currentDiverIdProvider.overrideWith((ref) => MockCurrentDiverIdNotifier()),
  ];

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: overrides(),
        child: const PlannedDivesPage(),
      ),
    );
    await settle(tester);
  }

  Future<void> pumpPane(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: overrides(),
        child: const PlanningSummaryWidget(),
      ),
    );
    await settle(tester);
  }

  Future<List<String>> savedNames(WidgetTester tester) async =>
      (await tester.runAsync(
        () async => [for (final p in await plans.getAllPlanSummaries()) p.name],
      ))!;

  /// Opens the selection bar's overflow menu and picks Delete.
  Future<void> deleteFromBar(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection_delete')));
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Delete'),
      ),
    );
    await settle(tester);
  }

  group('phone page', () {
    testWidgets('Select items, check two plans, delete them', (tester) async {
      await seedPlans(tester);
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alpha'));
      await tester.tap(find.text('Charlie'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      await deleteFromBar(tester);
      expect(find.text('Delete 2 items?'), findsOneWidget);
      await confirm(tester);

      expect(await savedNames(tester), ['Bravo']);
      expect(find.text('2 deleted'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('Bravo'), findsOneWidget);
    });

    testWidgets('cancelling the confirmation keeps the plans and the '
        'selection', (tester) async {
      await seedPlans(tester);
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bravo'));
      await tester.pumpAndSettle();
      await deleteFromBar(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);

      expect(await savedNames(tester), hasLength(3));
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('a selected series is deleted as a whole', (tester) async {
      await seedSeries(tester);
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reef day'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await deleteFromBar(tester);
      await confirm(tester);

      expect(await savedNames(tester), isEmpty);
      final stored = await tester.runAsync(() => series.getSeries('s1'));
      expect(stored, isNull);
    });

    testWidgets('no Select items without saved plans', (tester) async {
      await pumpPage(tester);

      expect(find.byTooltip('Select items'), findsNothing);
    });
  });

  group('desktop pane', () {
    testWidgets('Ctrl-click checks a plan, Shift-click extends the range', (
      tester,
    ) async {
      await seedPlans(tester);
      await pumpPane(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text('Alpha'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Charlie'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);

      await deleteFromBar(tester);
      await confirm(tester);

      expect(await savedNames(tester), isEmpty);
    });

    testWidgets('Escape leaves selection without deleting', (tester) async {
      await seedPlans(tester);
      await pumpPane(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('1 selected'), findsNothing);
      expect(await savedNames(tester), hasLength(3));
    });

    testWidgets('the selection bar stays in reach down a long list', (
      tester,
    ) async {
      // More plans than the pane shows, oldest last: Plan 0 at the bottom.
      await tester.runAsync(() async {
        for (var i = 0; i < 24; i++) {
          await plans.savePlan(
            divePlanFromState(
              seriesDiveState(id: 'p$i').copyWith(
                name: 'Plan $i',
                createdAt: DateTime(2026, 7, 1, i),
                updatedAt: DateTime(2026, 7, 1, i),
              ),
            ),
          );
        }
      });
      await pumpPane(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan 0'));
      await tester.pumpAndSettle();

      // Scrolled well past where the bar sits, it is still at the top.
      expect(find.text('1 selected').hitTestable(), findsOneWidget);
      await deleteFromBar(tester);
      await confirm(tester);

      final names = await savedNames(tester);
      expect(names, hasLength(23));
      expect(names, isNot(contains('Plan 0')));
    });
  });

  testWidgets('a failed delete says so, keeps the selection and deletes '
      'nothing, not even the rows before the failure', (tester) async {
    await seedPlans(tester);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides(),
          divePlanRepositoryProvider.overrideWithValue(
            _FailingRepository(failOn: 'bravo'),
          ),
        ],
        child: const PlannedDivesPage(),
      ),
    );
    await settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.text('Alpha')));
    c.read(planSeriesNotifierProvider);
    await tester.runAsync(() => openSavedPlan(c, 'alpha'));
    await tester.pump();

    await tester.tap(find.byTooltip('Select items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha'));
    await tester.tap(find.text('Bravo'));
    await tester.pumpAndSettle();
    await deleteFromBar(tester);
    await confirm(tester);

    expect(find.text('Something went wrong. Please try again.'), findsOne);
    // One transaction: Alpha, deleted before Bravo failed, is back.
    expect(await savedNames(tester), hasLength(3));
    expect(find.text('2 selected'), findsOneWidget);
    expect(c.read(divePlanNotifierProvider).id, 'alpha');
  });

  testWidgets('a delete that fails after removing the held plan rolls it '
      'back and keeps the planner', (tester) async {
    await seedPlans(tester);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides(),
          divePlanRepositoryProvider.overrideWithValue(
            _FailingRepository(failOn: 'alpha', afterDelete: true),
          ),
        ],
        child: const PlannedDivesPage(),
      ),
    );
    await settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.text('Alpha')));
    c.read(planSeriesNotifierProvider);
    await tester.runAsync(() => openSavedPlan(c, 'alpha'));
    await tester.pump();

    await tester.tap(find.byTooltip('Select items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await deleteFromBar(tester);
    await confirm(tester);

    expect(find.text('Something went wrong. Please try again.'), findsOne);
    expect(await savedNames(tester), contains('Alpha'));
    expect(c.read(divePlanNotifierProvider).id, 'alpha');
  });

  testWidgets('a delete that fails before removing the held plan keeps the '
      'planner as it is', (tester) async {
    await seedPlans(tester);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides(),
          divePlanRepositoryProvider.overrideWithValue(
            _FailingRepository(failOn: 'bravo'),
          ),
        ],
        child: const PlannedDivesPage(),
      ),
    );
    await settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.text('Bravo')));
    c.read(planSeriesNotifierProvider);
    await tester.runAsync(() => openSavedPlan(c, 'bravo'));
    await tester.pump();

    await tester.tap(find.byTooltip('Select items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bravo'));
    await tester.pumpAndSettle();
    await deleteFromBar(tester);
    await confirm(tester);

    expect(find.text('Something went wrong. Please try again.'), findsOne);
    expect(await savedNames(tester), contains('Bravo'));
    // Still saved, so the planner keeps it and whatever was edited in it.
    expect(c.read(divePlanNotifierProvider).id, 'bravo');
  });

  group('membership changed while the confirmation was open', () {
    const changed =
        'These plans changed in the meantime, so nothing was deleted. '
        'Check them and try again.';

    /// Selects the row [name], opens Delete's confirmation, runs [change]
    /// (a sync landing meanwhile), then confirms.
    Future<void> deleteAfter(
      WidgetTester tester,
      String name,
      Future<void> Function() change,
    ) async {
      await pumpPage(tester);
      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await deleteFromBar(tester);
      await tester.runAsync(change);
      await confirm(tester);
    }

    testWidgets('a plan that joined a series is not deleted', (tester) async {
      await seedPlans(tester);

      await deleteAfter(
        tester,
        'Alpha',
        () => series.saveSeries(
          StoredSeries(
            id: 's2',
            name: 'Alpha',
            dives: [
              StoredSeriesDive(
                plan: divePlanFromState(seriesDiveState(id: 'alpha')),
              ),
              StoredSeriesDive(
                plan: divePlanFromState(
                  seriesDiveState(
                    id: 'zulu',
                    surfaceInterval: const Duration(hours: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      expect(find.text(changed), findsOne);
      final stored = await tester.runAsync(() => series.getSeries('s2'));
      expect([for (final d in stored!.dives) d.plan.id], ['alpha', 'zulu']);
    });

    testWidgets('a series that gained a dive is not deleted', (tester) async {
      await seedSeries(tester);

      await deleteAfter(
        tester,
        'Reef day',
        () => series.saveSeries(
          StoredSeries(
            id: 's1',
            name: 'Reef day',
            dives: [
              for (final (id, hours) in [('a', 0), ('b', 2), ('c', 2)])
                StoredSeriesDive(
                  plan: divePlanFromState(
                    seriesDiveState(
                      id: id,
                      surfaceInterval: hours == 0
                          ? null
                          : Duration(hours: hours),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

      expect(find.text(changed), findsOne);
      final stored = await tester.runAsync(() => series.getSeries('s1'));
      expect(stored!.dives, hasLength(3));
    });

    testWidgets('a row that changes part way through the delete stops it, '
        'and the rows before it come back', (tester) async {
      await seedPlans(tester);
      await seedSeries(tester);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // While the series' first dive is deleted, Alpha joins a series.
      final hooked = _HookedRepository((id) async {
        if (id != 'a') return;
        await series.saveSeries(
          StoredSeries(
            id: 's2',
            name: 'Alpha',
            dives: [
              StoredSeriesDive(
                plan: divePlanFromState(seriesDiveState(id: 'alpha')),
              ),
              StoredSeriesDive(
                plan: divePlanFromState(
                  seriesDiveState(
                    id: 'zulu',
                    surfaceInterval: const Duration(hours: 1),
                  ),
                ),
              ),
            ],
          ),
        );
      });
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...overrides(),
            divePlanRepositoryProvider.overrideWithValue(hooked),
          ],
          child: const PlannedDivesPage(),
        ),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reef day'));
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      await deleteFromBar(tester);
      await confirm(tester);

      expect(find.text(changed), findsOne);
      // Checked in the delete's own transaction, so the series deleted
      // before Alpha changed is rolled back with it.
      final stored = await tester.runAsync(() => series.getSeries('s1'));
      expect(stored!.dives, hasLength(2));
      expect(await savedNames(tester), contains('Alpha'));
    });

    testWidgets('a series whose dives cannot be opened is still deleted', (
      tester,
    ) async {
      await seedSeries(tester);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...overrides(),
            divePlanSeriesRepositoryProvider.overrideWithValue(
              _UnreadableSeriesRepository(plans: plans),
            ),
          ],
          child: const PlannedDivesPage(),
        ),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Select items'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reef day'));
      await tester.pumpAndSettle();
      await deleteFromBar(tester);
      await confirm(tester);

      expect(find.text('1 deleted'), findsOneWidget);
      expect(await savedNames(tester), isEmpty);
    });
  });

  testWidgets('Delete still works while the list reloads', (tester) async {
    await seedPlans(tester);
    // The first read answers; a reload (a watched dependency changed) hangs
    // until the test is over, so the provider stays loading with the rows it
    // had. A plain refresh would not show the bug: `when` keeps data there.
    final hang = Completer<List<DivePlanSummary>>();
    var reads = 0;
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides(),
          divePlanSummariesProvider.overrideWith((ref) {
            ref.watch(currentDiverIdProvider);
            return ++reads == 1 ? plans.getAllPlanSummaries() : hang.future;
          }),
        ],
        child: const PlannedDivesPage(),
      ),
    );
    await settle(tester);
    final c = ProviderScope.containerOf(tester.element(find.text('Alpha')));

    await tester.tap(find.byTooltip('Select items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await c.read(currentDiverIdProvider.notifier).setCurrentDiver('other');
    await tester.pump();
    expect(c.read(divePlanSummariesProvider).isReloading, isTrue);
    expect(find.text('Alpha'), findsOneWidget);

    await deleteFromBar(tester);

    expect(find.text('Delete 1 item?'), findsOneWidget);
  });

  testWidgets('deleting the plan the planner holds clears the planner', (
    tester,
  ) async {
    await seedPlans(tester);
    await pumpPage(tester);
    final c = ProviderScope.containerOf(tester.element(find.text('Alpha')));
    c.read(planSeriesNotifierProvider);
    await tester.runAsync(() => openSavedPlan(c, 'alpha'));
    await tester.pump();
    expect(c.read(divePlanNotifierProvider).id, 'alpha');

    await tester.tap(find.byTooltip('Select items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await deleteFromBar(tester);
    await confirm(tester);

    expect(c.read(divePlanNotifierProvider).id, isNot('alpha'));
    expect(c.read(divePlanNotifierProvider).segments, isEmpty);
  });
}
