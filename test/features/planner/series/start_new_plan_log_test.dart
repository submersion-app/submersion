import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_log_state.dart';
import 'package:submersion/features/planner/presentation/providers/plan_log_update.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
import 'package:submersion/features/planner/presentation/start_new_plan.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A fresh start against what the log holds for the plan (issue #5872): a
/// removed dive's entry still owed the offer to delete it keeps the series,
/// one that owes nothing does not, and an update still writing keeps the
/// plan it will save.
void main() {
  late ProviderContainer c;
  final nine = DateTime.utc(2026, 10, 27, 9);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setUpTestDatabase();
    final prefs = await SharedPreferences.getInstance();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 18, bottomTimeMinutes: 20);
    c.read(planSeriesNotifierProvider);
  });

  tearDown(tearDownTestDatabase);

  PlanSeriesNotifier series() => c.read(planSeriesNotifierProvider.notifier);

  String? linkOf(int index) =>
      c.read(planSeriesNotifierProvider).dives[index].state.linkedDiveId;

  /// A saved series of three dives, each with a planned entry, saved again
  /// without its second dive; before saving, [beforeRemoving] runs on the
  /// second dive's entry.
  Future<void> savedWithoutSecondDive({
    Future<void> Function(String entryId)? beforeRemoving,
  }) async {
    series().setSelectedStart(nine);
    series().addDive();
    series().addDive();
    series().fillAllTanks();
    await updatePlannedDives(c);
    await beforeRemoving?.call(linkOf(1)!);
    series().removeDive(1);
    await saveCurrentSeries(c);
    // What the log holds for the series, as the planner page reads it.
    await c.read(plannedDivesLogStateProvider.future);
    expect(series().removedLinkedDiveIds, isNotEmpty);
    expect(c.read(planSeriesDirtyProvider), isFalse);
  }

  test(
    'a removed dive whose entry is still planned keeps the series',
    () async {
      await savedWithoutSecondDive();
      final held = c.read(divePlanNotifierProvider).id;

      expect(startNewPlanUnlessUnsaved(c.read), isFalse);
      expect(c.read(divePlanNotifierProvider).id, held);
    },
  );

  test('a removed dive whose entry has been dived owes nothing, so a new plan '
      'starts', () async {
    await savedWithoutSecondDive(
      beforeRemoving: (entryId) =>
          c.read(diveRepositoryProvider).convertPlanToActualDive(entryId),
    );
    final held = c.read(divePlanNotifierProvider).id;

    expect(startNewPlanUnlessUnsaved(c.read), isTrue);
    expect(c.read(divePlanNotifierProvider).id, isNot(held));
  });

  test('an update still writing keeps the plan it will save', () async {
    await updatePlannedDives(c);
    expect(c.read(planSeriesDirtyProvider), isFalse);
    final held = c.read(divePlanNotifierProvider).id;

    final writing = updatePlannedDives(c);
    expect(startNewPlanUnlessUnsaved(c.read), isFalse);
    await writing;

    expect(c.read(divePlanNotifierProvider).id, held);
    expect(startNewPlanUnlessUnsaved(c.read), isTrue);
  });
}
