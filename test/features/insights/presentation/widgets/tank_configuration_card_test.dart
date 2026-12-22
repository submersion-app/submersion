import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/horizontal_category_bar_chart.dart';
import 'package:submersion/features/insights/presentation/widgets/tank_configuration_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../recording_insights_repository.dart';

/// Issue #3421: the Gas page's tank configuration card.
void main() {
  const noCandidates = (tankIds: <String>[], diveIds: <String>[]);

  Future<void> pumpCard(WidgetTester tester, TankConfigurationStats stats) {
    return tester
        .pumpWidget(
          ProviderScope(
            overrides: [
              tankConfigurationStatsProvider.overrideWith((ref) async => stats),
              twinSetCandidatesProvider.overrideWith(
                (ref) async => noCandidates,
              ),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SingleChildScrollView(child: TankConfigurationCard()),
              ),
            ),
          ),
        )
        .then((_) => tester.pump());
  }

  const tenDives = TankConfigurationStats(
    totalDives: 10,
    baseCounts: {
      TankBaseConfiguration.singleBackmount: 4,
      TankBaseConfiguration.sidemount: 6,
    },
    extraCounts: {},
  );

  testWidgets('shows configuration rows by count with count and percent', (
    tester,
  ) async {
    await pumpCard(tester, tenDives);

    final chart = tester.widget<HorizontalCategoryBarChart>(
      find.byType(HorizontalCategoryBarChart).first,
    );
    expect(chart.data.map((e) => e.label), ['Sidemount', 'Single backmount']);
    expect(find.text('6 · 60%'), findsOneWidget);
    expect(find.text('4 · 40%'), findsOneWidget);
  });

  testWidgets('hides zero rows', (tester) async {
    await pumpCard(tester, tenDives);

    expect(find.text('Rebreather'), findsNothing);
    expect(find.text('No cylinders logged'), findsNothing);
  });

  testWidgets('hides the extras group when no dive has an extra', (
    tester,
  ) async {
    await pumpCard(tester, tenDives);

    expect(find.text('Extras'), findsNothing);
    expect(find.byType(HorizontalCategoryBarChart), findsOneWidget);
  });

  testWidgets('shows extras as a share of all dives', (tester) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.sidemount: 10},
        extraCounts: {
          TankConfigurationExtra.stages: 3,
          TankConfigurationExtra.multiGas: 5,
        },
      ),
    );

    expect(find.text('Extras'), findsOneWidget);
    final extras = tester.widget<HorizontalCategoryBarChart>(
      find.byType(HorizontalCategoryBarChart).last,
    );
    expect(extras.data.map((e) => e.label), ['Multi-gas', 'Stage(s)']);
    expect(find.text('3 · 30%'), findsOneWidget);
  });

  testWidgets('both groups draw against all dives', (tester) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.sidemount: 10},
        extraCounts: {TankConfigurationExtra.stages: 3},
      ),
    );

    final charts = tester.widgetList<HorizontalCategoryBarChart>(
      find.byType(HorizontalCategoryBarChart),
    );
    expect(charts.map((c) => c.scaleTo), [10, 10]);
  });

  testWidgets('shows the note', (tester) async {
    await pumpCard(tester, tenDives);

    expect(find.textContaining('Twin Set'), findsOneWidget);
  });

  // The counting rules for the gas extras live in the info sheet, each only
  // while its row is on the card.
  const decoBody = 'Counts dives that carried a cylinder with the Deco role';
  const multiBody = 'Counts dives that breathed two different open-circuit';
  const sidemountRebreatherBody =
      "Counts rebreather dives whose rebreather, in the dive's equipment";

  // Issue #5785: the row, and the sheet's term only while it is counted.
  const withSidemountRebreather = TankConfigurationStats(
    totalDives: 10,
    baseCounts: {
      TankBaseConfiguration.rebreather: 7,
      TankBaseConfiguration.sidemountRebreather: 3,
    },
    extraCounts: {},
  );

  Future<void> openInfo(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the sidemount rebreather row', (tester) async {
    await pumpCard(tester, withSidemountRebreather);
    expect(find.text('Sidemount rebreather'), findsOneWidget);
    expect(find.text('Rebreather'), findsOneWidget);
  });

  testWidgets('lets a configuration label wrap to a second line', (
    tester,
  ) async {
    await pumpCard(tester, withSidemountRebreather);
    for (final chart in tester.widgetList<HorizontalCategoryBarChart>(
      find.byType(HorizontalCategoryBarChart),
    )) {
      expect(chart.labelMaxLines, 2);
    }
  });

  testWidgets('explains sidemount rebreather in the info sheet when counted', (
    tester,
  ) async {
    await pumpCard(tester, withSidemountRebreather);
    await openInfo(tester);
    expect(find.textContaining(sidemountRebreatherBody), findsOneWidget);
  });

  testWidgets('leaves sidemount rebreather out of the sheet when not counted', (
    tester,
  ) async {
    await pumpCard(tester, tenDives);
    await openInfo(tester);
    expect(find.textContaining(sidemountRebreatherBody), findsNothing);
  });

  testWidgets('explains the gas extras in the info sheet, not on the card', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.singleBackmount: 10},
        extraCounts: {
          TankConfigurationExtra.decoGas: 9,
          TankConfigurationExtra.multiGas: 8,
        },
      ),
    );

    expect(find.textContaining(decoBody), findsNothing);
    expect(find.textContaining(multiBody), findsNothing);

    await openInfo(tester);

    expect(find.textContaining(decoBody), findsOneWidget);
    expect(find.textContaining(multiBody), findsOneWidget);
  });

  testWidgets('the info sheet explains only multi-gas when only it shows', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.singleBackmount: 10},
        extraCounts: {TankConfigurationExtra.multiGas: 4},
      ),
    );
    await openInfo(tester);

    expect(find.textContaining(multiBody), findsOneWidget);
    expect(find.textContaining(decoBody), findsNothing);
  });

  testWidgets('the info sheet explains only deco gas when only it shows', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.singleBackmount: 10},
        extraCounts: {TankConfigurationExtra.decoGas: 4},
      ),
    );
    await openInfo(tester);

    expect(find.textContaining(decoBody), findsOneWidget);
    expect(find.textContaining(multiBody), findsNothing);
  });

  testWidgets('the info sheet leaves out the gas extras with no extras', (
    tester,
  ) async {
    await pumpCard(tester, tenDives);
    await openInfo(tester);

    expect(find.textContaining(decoBody), findsNothing);
    expect(find.textContaining(multiBody), findsNothing);
  });

  testWidgets('the info sheet leaves out the gas extras with only stages', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TankConfigurationStats(
        totalDives: 10,
        baseCounts: {TankBaseConfiguration.sidemount: 10},
        extraCounts: {TankConfigurationExtra.stages: 3},
      ),
    );
    expect(find.text('Stage(s)'), findsOneWidget);
    await openInfo(tester);

    expect(find.textContaining(decoBody), findsNothing);
    expect(find.textContaining(multiBody), findsNothing);
  });

  testWidgets('the info sheet drops the gas extras while the rows reload', (
    tester,
  ) async {
    // A filter change re-runs the stats; until they arrive the card shows a
    // spinner and no rows, so the sheet must not describe the old ones.
    final reload = Completer<TankConfigurationStats>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tankConfigurationStatsProvider.overrideWith((ref) async {
            if (ref.watch(_generationProvider) == 0) {
              return const TankConfigurationStats(
                totalDives: 10,
                baseCounts: {TankBaseConfiguration.singleBackmount: 10},
                extraCounts: {
                  TankConfigurationExtra.decoGas: 9,
                  TankConfigurationExtra.multiGas: 8,
                },
              );
            }
            return reload.future;
          }),
          twinSetCandidatesProvider.overrideWith((ref) async => noCandidates),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: TankConfigurationCard()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Deco gas'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TankConfigurationCard)),
    );
    container.read(_generationProvider.notifier).bump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The spinner never settles, so pump the sheet's animation by hand.
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining(decoBody), findsNothing);
    expect(find.textContaining(multiBody), findsNothing);
  });

  testWidgets(
    'shows the twin set note above the explanation when there are candidates',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tankConfigurationStatsProvider.overrideWith(
              (ref) async => tenDives,
            ),
            twinSetCandidatesProvider.overrideWith(
              (ref) async => (tankIds: ['t1', 't2'], diveIds: ['d1', 'd2']),
            ),
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(child: TankConfigurationCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final note = find.text(
        '2 dives have cylinders that look like a twin set.',
      );
      expect(note, findsOneWidget);
      expect(
        tester.getTopLeft(note).dy,
        lessThan(tester.getTopLeft(find.textContaining('role is Twin Set')).dy),
      );
    },
  );

  Future<void> pumpWith(
    WidgetTester tester,
    Future<TankConfigurationStats> Function() load,
  ) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        tankConfigurationStatsProvider.overrideWith((ref) => load()),
        twinSetCandidatesProvider.overrideWith((ref) async => noCandidates),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: TankConfigurationCard()),
        ),
      ),
    ),
  );

  testWidgets('shows a spinner while loading', (tester) async {
    final pending = Completer<TankConfigurationStats>();
    await pumpWith(tester, () => pending.future);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(TankConfigurationStats.empty);
    await tester.pump();
  });

  testWidgets('a failed load shows the error state', (tester) async {
    await pumpWith(tester, () async => throw StateError('query failed'));
    await tester.pump();

    expect(find.text('Unable to load cylinder configuration'), findsOneWidget);
  });

  testWidgets('the twin set note shows even when the filter leaves no dives', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tankConfigurationStatsProvider.overrideWith(
            (ref) async => TankConfigurationStats.empty,
          ),
          twinSetCandidatesProvider.overrideWith(
            (ref) async => (tankIds: ['t1'], diveIds: ['d1']),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: TankConfigurationCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No dives to show'), findsOneWidget);
    expect(
      find.text('1 dive has a cylinder that looks like a twin set.'),
      findsOneWidget,
    );
  });

  testWidgets('empty stats show the empty state', (tester) async {
    await pumpCard(tester, TankConfigurationStats.empty);

    expect(find.text('No dives to show'), findsOneWidget);
    expect(find.byType(HorizontalCategoryBarChart), findsNothing);
  });

  group('tapping a bar (#3804)', () {
    late RecordingInsightsRepository repository;

    setUp(() => repository = RecordingInsightsRepository());

    Future<ProviderContainer> pumpRouted(
      WidgetTester tester,
      TankConfigurationStats stats, {
      DiveFilterState insightsFilter = const DiveFilterState(),
    }) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/insights',
        routes: [
          GoRoute(
            path: '/insights',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: TankConfigurationCard()),
            ),
          ),
          GoRoute(path: '/dives', builder: (_, _) => const Text('dive list')),
        ],
      );
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          overrides: [
            ...await getBaseOverrides(),
            insightsFilterProvider.overrideWith((ref) => insightsFilter),
            insightsRepositoryProvider.overrideWithValue(repository),
            tankConfigurationStatsProvider.overrideWith((ref) async => stats),
            twinSetCandidatesProvider.overrideWith((ref) async => noCandidates),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(TankConfigurationCard)),
      );
    }

    ConditionNode field(String key, QueryValue value) =>
        ConditionNode(FieldPath([key]), QueryOp.eq, value);

    // The count sort puts Sidemount above Single backmount, the reverse of
    // the stats' own order, so the row index alone says nothing.
    testWidgets('a bar opens the configuration it shows after the sort', (
      tester,
    ) async {
      final container = await pumpRouted(
        tester,
        tenDives,
        insightsFilter: const DiveFilterState(minDepth: 18),
      );

      await tester.tap(find.text('Single backmount'));
      await tester.pumpAndSettle();

      expect(find.text('dive list'), findsOneWidget);
      expect(repository.lastFilter?.minDepth, 18);
      expect(
        repository.lastFilter?.query,
        AndNode([
          field('tankConfig', const EnumValue('singleBackmount')),
          field('planned', const BoolValue(false)),
          field('draft', const BoolValue(false)),
          field('excludedFromStats', const BoolValue(false)),
        ]),
      );
      expect(
        container.read(diveFilterProvider).diveIdsLabel,
        'Cylinder configuration: Single backmount',
      );
    });

    testWidgets('an extra opens that extra', (tester) async {
      final container = await pumpRouted(
        tester,
        const TankConfigurationStats(
          totalDives: 10,
          baseCounts: {TankBaseConfiguration.singleBackmount: 10},
          extraCounts: {
            TankConfigurationExtra.stages: 2,
            TankConfigurationExtra.multiGas: 7,
          },
        ),
      );

      await tester.tap(find.text('Stage(s)'));
      await tester.pumpAndSettle();

      expect(
        repository.lastFilter?.query,
        AndNode([
          field('stages', const BoolValue(true)),
          field('planned', const BoolValue(false)),
          field('draft', const BoolValue(false)),
          field('excludedFromStats', const BoolValue(false)),
        ]),
      );
      expect(container.read(diveFilterProvider).diveIds, ['d1']);
    });
  });
}

/// Stands in for an Insights filter change: bumping it re-runs the stats.
final _generationProvider = NotifierProvider<_Generation, int>(_Generation.new);

class _Generation extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}
