import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_outings_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/media_ribbon_providers.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

// The Home page under test with every provider it reads faked, shared by
// the Home page tests.

/// How often each counted provider was built, by name.
final builds = <String, int>{};

T _count<T>(String name, T value) {
  builds.update(name, (n) => n + 1, ifAbsent: () => 1);
  return value;
}

final _dives = [
  Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 11, 8, 10),
    maxDepth: 18.4,
    runtime: const Duration(minutes: 52),
    site: const DiveSite(id: 's1', name: 'Salt Pier'),
  ),
];

DiveStatistics _stats(int dives) => DiveStatistics(
  totalDives: dives,
  totalTimeSeconds: dives * 3000,
  maxDepth: 30,
  avgMaxDepth: 20,
  totalSites: dives == 0 ? 0 : 1,
);

const _gauges = DashboardGauges(
  hasGear: true,
  insurance: null,
  noFlyStatus: null,
  daysSinceLastDive: 12,
);

Future<void> pumpHome(
  WidgetTester tester, {
  double width = 1280,
  double height = 3000,
  double textScale = 1,
  int dives = 1,
  AppSettings settings = const AppSettings(),
  bool demo = false,
  List<Dive> onThisDay = const [],
  List<Override> extra = const [],
  DashboardGauges gauges = _gauges,
  bool gaugesFail = false,
  Diver? diver,
  HomeKeyNumbers? keyNumbers,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  builds.clear();
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(settings),
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const DashboardPage()),
      GoRoute(
        path: '/settings/appearance/home',
        builder: (_, _) => const Scaffold(),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        demoModeActiveProvider.overrideWithValue(demo),
        currentDiverProvider.overrideWith((ref) async => null),
        diverCountProvider.overrideWith((ref) async => 1),
        dashboardDiverProvider.overrideWith((ref) async => diver),
        dashboardGaugesProvider.overrideWith(
          (ref) async => gaugesFail
              ? throw StateError('no gauges')
              : _count('gauges', gauges),
        ),
        diveStatisticsProvider.overrideWith(
          (ref) async => _count('stats', _stats(dives)),
        ),
        recentDivesProvider.overrideWith(
          (ref) async => _count('recentDives', dives == 0 ? <Dive>[] : _dives),
        ),
        homeKeyNumbersProvider.overrideWith(
          (ref) async => _count(
            'keyNumbers',
            keyNumbers ??
                HomeKeyNumbers(
                  careerDives: dives,
                  careerTimeSeconds: dives * 3000,
                ),
          ),
        ),
        homeActivityDaysProvider.overrideWith(
          (ref) async => _count('activity', <DateTime, int>{}),
        ),
        homeRecentOutingsProvider.overrideWith(
          (ref) async => _count('outings', <HomeOuting>[]),
        ),
        homeMonthlyDivesProvider.overrideWith(
          (ref) async => _count('months', [
            for (var m = 1; m <= 12; m++) MonthCount(2026, m, m % 4),
          ]),
        ),
        homeSacSeriesProvider.overrideWith((ref) async => _count('sac', [])),
        homeAveragesProvider.overrideWith(
          (ref) async => _count('averages', (
            averages: const HomeAverages(
              maxDepth: 20,
              runtimeSeconds: 2800,
              diveCount: 10,
            ),
            sac: null,
          )),
        ),
        homeGasMixProvider.overrideWith(
          (ref) async => _count('gasMix', [
            DistributionSegment(label: 'Air', count: 1, percentage: 100),
          ]),
        ),
        homeDiveTypesProvider.overrideWith(
          (ref) async => _count('diveTypes', <DistributionSegment>[]),
        ),
        homeTopBuddiesProvider.overrideWith(
          (ref) async => _count('buddies', <RankingItem>[]),
        ),
        homeRecentSpeciesProvider.overrideWith(
          (ref) async => _count('species', const <SpeciesSighting>[]),
        ),
        homeGearServiceProvider.overrideWith(
          (ref) async => _count('gear', <GearServiceBar>[]),
        ),
        homeComingDueProvider.overrideWith(
          (ref) async => _count('comingDue', <ComingDueItem>[]),
        ),
        homeLatestDiveProvider.overrideWith(
          (ref) async => _count('profile', null),
        ),
        recentMediaProvider.overrideWith(
          (ref) async => _count('photos', <MediaItem>[]),
        ),
        recentSitesProvider.overrideWith(
          (ref) async => _count('sites', <RecentSitePin>[]),
        ),
        onThisDayProvider.overrideWith(
          (ref) async => _count('onThisDay', onThisDay),
        ),
        activeCoursesProgressProvider.overrideWith(
          (ref) async => _count('courses', []),
        ),
        draftDivesProvider.overrideWith(
          (ref) async => _count('drafts', <Dive>[]),
        ),
        homeTripChecklistProvider.overrideWith((ref) async => null),
        preDiveActiveSessionProvider.overrideWith((ref) async => null),
        preDiveSessionsProvider.overrideWith((ref) async => []),
        preDiveTemplatesProvider.overrideWith((ref) async => []),
        homeSpeciesCountProvider.overrideWith((ref) async => 0),
        ...extra,
      ].cast(),
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
