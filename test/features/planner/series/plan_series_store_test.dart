import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/series_follow.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_state_outcome.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_follow_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import 'series_fixtures.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Saving and opening a series through the planner (issue #3565).
void main() {
  late ProviderContainer c;

  /// The followed dive, as the dive log would analyse it: a heavy load.
  SeriesFollow? followed;
  var dives = <Dive>[];

  setUp(() async {
    await setUpTestDatabase();
    followed = null;
    dives = [];
    c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        divesProvider.overrideWith((ref) async => dives),
        seriesFollowProvider.overrideWith((ref, id) async => followed),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 25);
    c.read(planSeriesNotifierProvider);
  });

  tearDown(tearDownTestDatabase);

  PlanSeriesNotifier series() => c.read(planSeriesNotifierProvider.notifier);
  DivePlanState editor() => c.read(divePlanNotifierProvider);

  test(
    'forwarding a saved series preserves a missing seed without sharing the log',
    () async {
      series().addDive();
      final original = await currentStoredSeries(c);
      const config = PlanEngineConfig();
      expect(
        seriesFromSubplanJson(
          seriesToSubplanJson(original, config),
        )!.startingExposureOmitted,
        isFalse,
      );
      final file = seriesToSubplanJson(
        original.copyWith(followedDiveId: 'private-seed'),
        config,
      );
      expect(file, isNot(contains('private-seed')));
      final imported = seriesFromSubplanJson(file)!;
      expect(imported.followedDiveId, isNull);
      expect(imported.startingExposureOmitted, isTrue);
      expect(imported.copyWith(), imported);
      final repo = c.read(divePlanSeriesRepositoryProvider);
      final saved = await repo.saveSeries(imported);
      expect(saved.startingExposureOmitted, isTrue);
      await openSavedPlan(c, saved.dives.first.plan.id);
      series().renameSelected('Forwarded');
      await saveCurrentSeries(c);
      final reopened = (await repo.getSeries(saved.id))!;
      final copy = (await repo.duplicateSeries(saved.id))!;
      for (final row in [reopened, copy, await currentStoredSeries(c)]) {
        expect(row.followedDiveId, isNull);
        final forwarded = seriesToSubplanJson(row, config);
        expect(forwarded, isNot(contains('private-seed')));
        expect(
          seriesFromSubplanJson(forwarded)!.startingExposureOmitted,
          isTrue,
        );
      }
    },
  );

  test('a series reopens with its dives, names and intervals', () async {
    series().addDive();
    series().renameSelected('Wreck');
    c
        .read(divePlanNotifierProvider.notifier)
        .setSurfaceInterval(const Duration(hours: 2));
    await saveCurrentSeries(c);
    final saved = c.read(planSeriesNotifierProvider);
    final planId = saved.dives[1].state.id;

    c.read(divePlanNotifierProvider.notifier).newPlan();
    expect(c.read(planSeriesNotifierProvider).dives, hasLength(1));

    await openSavedPlan(c, planId);

    final opened = c.read(planSeriesNotifierProvider);
    expect(opened.id, saved.id);
    expect(opened.dives, hasLength(2));
    expect(opened.selectedIndex, 1);
    expect(opened.selected.name, 'Wreck');
    expect(editor().surfaceInterval, const Duration(hours: 2));
    expect(editor().initialTissueState, isNotNull);
    expect(opened.isDirty, isFalse);
  });

  test("each saved dive stores its table's runtime (#5240)", () async {
    series().addDive();
    await saveCurrentSeries(c);

    final stored = await currentStoredSeries(c);
    final results = c.read(planSeriesResultsProvider);

    for (final (i, dive) in stored.dives.indexed) {
      expect(
        dive.summaryPrintedRuntimeMinutes,
        planScheduleMinutes(results[i].outcome).runtime,
      );
    }
    final listed = await c
        .read(divePlanRepositoryProvider)
        .getAllPlanSummaries();
    expect(listed.map((p) => p.printedRuntimeMinutes), everyElement(isNotNull));
  });

  test('saving leaves nothing to save; any change on any dive does', () async {
    series().addDive();
    expect(c.read(planSeriesDirtyProvider), isTrue);
    await saveCurrentSeries(c);
    expect(c.read(planSeriesDirtyProvider), isFalse);

    c.read(divePlanNotifierProvider.notifier).updateGradientFactors(30, 70);
    series().select(0);
    expect(editor().isDirty, isFalse);
    expect(c.read(planSeriesDirtyProvider), isTrue);
  });

  test('an edit made while a save runs is kept, still unsaved', () async {
    series().addDive();
    final saving = saveCurrentSeries(c);
    series().renameSelected('Night dive');
    await saving;

    final now = c.read(planSeriesNotifierProvider);
    expect(now.id, isNotNull);
    expect(now.selected.name, 'Night dive');
    expect(now.isDirty, isTrue);
  });

  test('naming or removing a dive is a change to save', () async {
    series().addDive();
    await saveCurrentSeries(c);

    series().renameSelected('Wreck');
    expect(c.read(planSeriesDirtyProvider), isTrue);
    await saveCurrentSeries(c);
    expect(c.read(planSeriesDirtyProvider), isFalse);

    series().removeDive(1);
    expect(c.read(planSeriesDirtyProvider), isTrue);
  });

  test('an ordinary plan opens as it always has', () async {
    await c.read(divePlanNotifierProvider.notifier).save();
    final id = editor().id;
    c.read(divePlanNotifierProvider.notifier).newPlan();

    await openSavedPlan(c, id);

    expect(editor().id, id);
    expect(c.read(planSeriesNotifierProvider).id, isNull);
    expect(c.read(planSeriesSavesAsSeriesProvider), isFalse);
  });

  test('a saved followed plan reopens with what it carries, not as a fresh '
      'diver', () async {
    final compartments = computeOutcomeForState(
      seriesDiveState(depth: 40, bottomMinutes: 40),
      config: const PlanEngineConfig(),
    ).endTissue.compartments;
    final end = DateTime(2026, 10, 27, 8);
    await c
        .read(diveRepositoryProvider)
        .createDive(loggedDive('logged', end, number: 7));
    followed = SeriesFollow(
      loggedDives: [seriesLoggedDive('logged', end, otu: 40, number: 7)],
      endTissues: compartments,
      endCns: 45,
    );
    series().followDive(followed!, surfaceInterval: const Duration(hours: 1));
    final before = c.read(planOutcomeProvider);
    expect(editor().initialTissueState, isNotNull);

    await saveCurrentSeries(c);
    final id = editor().id;
    c.read(divePlanNotifierProvider.notifier).newPlan();
    await openSavedPlan(c, id);

    final after = c.read(planOutcomeProvider);
    expect(c.read(planSeriesNotifierProvider).follow?.followed.id, 'logged');
    expect(after.runtimeSeconds, before.runtimeSeconds);
    expect(after.cnsEnd, before.cnsEnd);
    expect(after.otuTotal, before.otuTotal);
    expect(after.stops.length, before.stops.length);
  });

  test('a followed first dive is stored at its own pressure, not what the '
      'logged dive left', () async {
    final end = DateTime(2026, 10, 27, 8);
    await c
        .read(diveRepositoryProvider)
        .createDive(loggedDive('logged', end, number: 7));
    followed = SeriesFollow(
      loggedDives: [seriesLoggedDive('logged', end, number: 7)],
      endTanks: const [
        DiveTank(
          id: 'logged-back',
          volume: 12,
          startPressure: 220,
          endPressure: 90,
          gasMix: ean32,
        ),
      ],
    );
    series().followDive(followed!, surfaceInterval: const Duration(hours: 1));
    expect(editor().tanks.single.startPressure, 90);

    await saveCurrentSeries(c);

    final stored = await c
        .read(divePlanRepositoryProvider)
        .getPlan(editor().id);
    expect(stored!.tanks.single.startPressure, 220);
    // The editor still plans from what the logged dive left.
    expect(editor().tanks.single.startPressure, 90);
  });

  test(
    'a saved series cut back to one dive saves as an ordinary plan',
    () async {
      series().addDive();
      await saveCurrentSeries(c);
      final seriesId = c.read(planSeriesNotifierProvider).id!;
      final kept = c.read(planSeriesNotifierProvider).dives.first.state.id;

      series().removeDive(1);
      expect(c.read(planSeriesSavesAsSeriesProvider), isTrue);
      await saveCurrentSeries(c);

      expect(c.read(planSeriesNotifierProvider).id, isNull);
      expect(c.read(planSeriesDirtyProvider), isFalse);
      expect(c.read(planSeriesSavesAsSeriesProvider), isFalse);
      expect(
        await c.read(divePlanSeriesRepositoryProvider).getSeries(seriesId),
        isNull,
      );
      final summaries = await c
          .read(divePlanRepositoryProvider)
          .getAllPlanSummaries();
      expect(summaries.map((s) => s.id), [kept]);
      expect(summaries.single.seriesId, isNull);
    },
  );

  test('a saved followed dive that stops following saves as an ordinary '
      'plan', () async {
    final end = DateTime(2026, 10, 27, 8);
    await c
        .read(diveRepositoryProvider)
        .createDive(loggedDive('logged', end, number: 7));
    followed = SeriesFollow(
      loggedDives: [seriesLoggedDive('logged', end, number: 7)],
    );
    series().followDive(followed!, surfaceInterval: const Duration(hours: 1));
    await saveCurrentSeries(c);
    expect(c.read(planSeriesNotifierProvider).id, isNotNull);

    series().unfollow();
    await saveCurrentSeries(c);

    expect(c.read(planSeriesNotifierProvider).id, isNull);
    expect(c.read(planSeriesSavesAsSeriesProvider), isFalse);
    final summaries = await c
        .read(divePlanRepositoryProvider)
        .getAllPlanSummaries();
    expect(summaries.single.seriesId, isNull);
  });

  group('renamed from the saved plans sheet while open', () {
    DivePlanSummary summaryOf(String id, {String? seriesId}) => DivePlanSummary(
      id: id,
      name: 'renamed',
      updatedAt: DateTime(2026, 10, 27),
      seriesId: seriesId,
    );

    test('a series keeps the new name through its next save', () async {
      series().addDive();
      await saveCurrentSeries(c);
      final id = c.read(planSeriesNotifierProvider).id!;
      final first = c.read(planSeriesNotifierProvider).dives.first.state.id;

      await c
          .read(divePlanSeriesRepositoryProvider)
          .renameSeries(id, 'Wreck day');
      adoptRenameInPlanner(c, summaryOf(first, seriesId: id), 'Wreck day');

      expect(editor().name, 'Wreck day');
      expect(c.read(planSeriesDirtyProvider), isFalse);

      c
          .read(divePlanNotifierProvider.notifier)
          .setSurfaceInterval(const Duration(hours: 3));
      await saveCurrentSeries(c);
      final stored = await c
          .read(divePlanSeriesRepositoryProvider)
          .getSeries(id);
      expect(stored!.name, 'Wreck day');
      expect(stored.dives.map((d) => d.plan.name), everyElement('Wreck day'));
    });

    test('a plan takes the new name and stays saved', () async {
      final saved = await c
          .read(divePlanRepositoryProvider)
          .savePlan(divePlanFromState(seriesDiveState(id: 'solo')));
      await openSavedPlan(c, saved.id);

      await c
          .read(divePlanRepositoryProvider)
          .savePlan(saved.copyWith(name: 'Night dive'));
      adoptRenameInPlanner(c, summaryOf(saved.id), 'Night dive');

      expect(editor().name, 'Night dive');
      expect(editor().isDirty, isFalse);
    });

    test('another plan in the planner is left alone', () async {
      final before = editor().name;

      adoptRenameInPlanner(c, summaryOf('not-open'), 'Night dive');
      adoptRenameInPlanner(
        c,
        summaryOf(editor().id, seriesId: 'other-series'),
        'Night dive',
      );

      expect(editor().name, before);
    });
  });

  test('a series deleted through the planner leaves no plans', () async {
    series().addDive();
    await saveCurrentSeries(c);
    final saved = c.read(planSeriesNotifierProvider);

    await c.read(divePlanSeriesRepositoryProvider).deleteSeries(saved.id!);

    final summaries = await c
        .read(divePlanRepositoryProvider)
        .getAllPlanSummaries();
    expect(summaries, isEmpty);
  });

  test('a dive linked while another is selected keeps its link', () async {
    await c
        .read(diveRepositoryProvider)
        .createDive(loggedDive('dived', DateTime(2026, 10, 27, 8), number: 3));
    series().addDive();
    await saveCurrentSeries(c);
    final first = c.read(planSeriesNotifierProvider).dives.first.state.id;

    // The link action reaches only the dive in the editor; the first dive's
    // state in the series still has none.
    await c.read(divePlanRepositoryProvider).linkPlanToDive(first, 'dived');
    c.read(divePlanNotifierProvider.notifier).updateGradientFactors(30, 70);
    await saveCurrentSeries(c);

    final plan = await c.read(divePlanRepositoryProvider).getPlan(first);
    expect(plan!.linkedDiveId, 'dived');
    expect(
      c.read(planSeriesNotifierProvider).dives.first.state.linkedDiveId,
      'dived',
    );
  });
}
