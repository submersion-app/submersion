import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/career_totals.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';

ProviderContainer _container({
  List<double> sac = const [],
  List<Dive> recent = const [],
  bool gaugesFail = false,
  int species = 0,
  ({String id, String? title})? deepest,
  Map<DateTime, int> days = const {},
}) {
  final container = ProviderContainer(
    overrides: [
      careerTotalsProvider.overrideWith(
        (ref) async =>
            CareerTotals.from(loggedDives: 12, loggedTimeSeconds: 36000),
      ),
      yearInReviewProvider.overrideWith(
        (ref) async => const YearInReview(
          year: 2026,
          current: YearStats(diveCount: 5, totalSeconds: 9000, maxDepth: 30),
          previous: YearStats(diveCount: 7, totalSeconds: 12000),
        ),
      ),
      homeMonthlyDivesProvider.overrideWith((ref) async => const []),
      recentDivesProvider.overrideWith((ref) async => recent),
      daysSinceLastDiveProvider.overrideWith((ref) async => 4),
      homeSacSeriesProvider.overrideWith(
        (ref) async => [
          for (var i = 0; i < sac.length; i++)
            TrendDataPoint(
              date: DateTime(2026, 1, i + 1),
              value: sac[i],
              label: '',
            ),
        ],
      ),
      dashboardGaugesProvider.overrideWith(
        (ref) async => gaugesFail
            ? throw StateError('gauges')
            : const DashboardGauges(
                hasGear: false,
                insurance: null,
                noFlyStatus: null,
                daysSinceLastDive: null,
              ),
      ),
      homeTripChecklistProvider.overrideWith((ref) async => null),
      homeSpeciesCountProvider.overrideWith((ref) async => species),
      homeNewSpeciesThisYearProvider.overrideWith((ref) async => 0),
      homeDeepestThisYearProvider.overrideWith((ref) async => deepest),
      homeActivityDaysProvider.overrideWith((ref) async => days),
      homeRecentRuntimesProvider.overrideWith(
        (ref) async => const [2400, 3000],
      ),
      homeRecentDepthsProvider.overrideWith((ref) async => const [18, 30]),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('with no SAC, no trip and no dives those tiles are left out', () async {
    final n = await _container().read(homeKeyNumbersProvider.future);
    expect(n.careerDives, 12);
    expect(n.has(HomeKeyNumber.avgSac), isFalse);
    expect(n.has(HomeKeyNumber.nextTrip), isFalse);
    expect(n.has(HomeKeyNumber.lastDive), isFalse);
    expect(n.has(HomeKeyNumber.species), isFalse);
    expect(n.deepestThisYear, 30);
  });

  test('average SAC is the last ten, compared with the ten before', () async {
    final n = await _container(
      sac: [for (var i = 0; i < 20; i++) i < 10 ? 16.0 : 14.0],
      recent: [Dive(id: 'd', dateTime: DateTime(2026, 11, 16))],
    ).read(homeKeyNumbersProvider.future);
    expect(n.avgSac, 14);
    expect(n.avgSacChange, -2);
    expect(n.daysSinceLastDive, 4);
    expect(n.lastDiveId, 'd');
  });

  test('the last dive carries its depth and runtime', () async {
    final n = await _container(
      recent: [
        Dive(
          id: 'd',
          dateTime: DateTime(2026, 11, 16),
          maxDepth: 18.4,
          runtime: const Duration(minutes: 52),
        ),
      ],
    ).read(homeKeyNumbersProvider.future);
    expect(n.lastDiveMaxDepth, 18.4);
    expect(n.lastDiveRuntime, const Duration(minutes: 52));
  });

  // The last dive goes by its name, as its card does, and by its site
  // without one (issue #5470).
  test('the last dive goes by its name, then its site', () async {
    Future<String?> place(String? name) async {
      final n = await _container(
        recent: [
          Dive(
            id: 'd',
            dateTime: DateTime(2026, 11, 16),
            name: name,
            site: const DiveSite(id: 's', name: 'Salt Pier'),
          ),
        ],
      ).read(homeKeyNumbersProvider.future);
      return n.lastDiveTitle;
    }

    expect(await place('Deep Dive #3'), 'Deep Dive #3');
    expect(await place('   '), 'Salt Pier');
    expect(await place(null), 'Salt Pier');
  });

  test('the tiles get their recent runtimes, depths and days', () async {
    final n = await withClock(
      Clock.fixed(DateTime(2026, 3, 4, 9)),
      () => _container(
        days: {DateTime(2026, 3, 4): 2, DateTime(2026, 2, 3): 1},
      ).read(homeKeyNumbersProvider.future),
    );
    expect(n.runtimeSeries, [2400, 3000]);
    expect(n.depthSeries, [18, 30]);
    expect(n.recentDays, hasLength(homeRecentDayCount));
    // Thirty days ending today: 3 February is the first of them.
    expect(n.recentDays.first, 1);
    expect(n.recentDays.last, 2);
    expect(n.recentDays.reduce((a, b) => a + b), 3);
  });

  test(
    'the last dive\'s own day is marked even when no count has it',
    () async {
      final n = await _container(
        recent: [Dive(id: 'd', dateTime: DateTime(2026, 11, 16))],
      ).read(homeKeyNumbersProvider.future);
      // The fake says the last dive was four days ago.
      expect(n.recentDays[homeRecentDayCount - 1 - 4], 1);
    },
  );

  test('one SAC value gives an average and no comparison', () async {
    final n = await _container(
      sac: const [15],
    ).read(homeKeyNumbersProvider.future);
    expect(n.avgSac, 15);
    expect(n.avgSacChange, isNull);
  });

  test('a failing optional source leaves the other numbers', () async {
    final n = await _container(
      gaugesFail: true,
    ).read(homeKeyNumbersProvider.future);
    expect(n.careerDives, 12);
    expect(n.nextTrip, isNull);
  });

  test('a failing optional source is logged', () async {
    final captured = <LogEntry>[];
    final sub = LoggerService.logStream.listen(captured.add);
    addTearDown(sub.cancel);
    await _container(gaugesFail: true).read(homeKeyNumbersProvider.future);
    await pumpEventQueue();
    expect(
      captured.where(
        (e) => e.level == LogLevel.error && e.message.contains('key number'),
      ),
      isNotEmpty,
    );
  });

  test('the deepest tile gets its dive and the last dive its date', () async {
    final n = await _container(
      deepest: (id: 'd9', title: 'Blue Hole'),
      recent: [Dive(id: 'd12', dateTime: DateTime(2026, 11, 9, 10))],
    ).read(homeKeyNumbersProvider.future);
    expect(n.deepestDiveId, 'd9');
    expect(n.deepestDiveTitle, 'Blue Hole');
    expect(n.lastDiveDate, DateTime(2026, 11, 9, 10));
  });

  test('the window start keeps to the month it lands in', () {
    // 31 August six months back is 28 February, so the window opens on
    // 1 March; a leap day a year back opens on 1 March too.
    expect(
      homeWindowStart(DateTime(2026, 8, 31), months: 6),
      DateTime(2026, 3, 1),
    );
    expect(homeWindowStart(DateTime(2028, 2, 29)), DateTime(2027, 3, 1));
    expect(homeWindowStart(DateTime(2026, 11, 21)), DateTime(2025, 11, 22));
  });

  test('no change is claimed with fewer than ten earlier dives', () async {
    final n = await _container(
      sac: [for (var i = 0; i < 14; i++) 15.0],
    ).read(homeKeyNumbersProvider.future);
    expect(n.avgSac, 15);
    expect(n.avgSacChange, isNull);
  });

  test('the species tile reads the species count', () async {
    final n = await _container(
      species: 143,
    ).read(homeKeyNumbersProvider.future);
    expect(n.species, 143);
  });

  test(
    'a newest dive deleted before its detail read collapses the profile',
    () async {
      final container = ProviderContainer(
        overrides: [
          recentDivesProvider.overrideWith(
            (ref) async => [Dive(id: 'gone', dateTime: DateTime(2026))],
          ),
          diveProvider.overrideWith((ref, id) async => null),
        ],
      );
      addTearDown(container.dispose);
      expect(await container.read(homeLatestDiveProvider.future), isNull);
    },
  );

  test('days since the last dive count to the clock\'s today', () async {
    // Read from the clock, not the wall time, so the count follows the
    // local-day tick that refreshes it at midnight.
    final container = ProviderContainer(
      overrides: [
        recentDivesProvider.overrideWith(
          (ref) async => [Dive(id: 'd', dateTime: DateTime(2026, 3, 1, 10))],
        ),
      ],
    );
    addTearDown(container.dispose);
    final days = await withClock(
      Clock.fixed(DateTime(2026, 3, 4, 9)),
      () => container.read(daysSinceLastDiveProvider.future),
    );
    expect(days, 3);
  });
}
