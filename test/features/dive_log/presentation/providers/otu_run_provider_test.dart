import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

import '../../../../helpers/test_database.dart';

/// Tests for [otuRunProvider]: OTU over the run of consecutive diving days
/// that ends with a dive (#5215).
///
/// Also regression coverage for issue #407: the total must only include the
/// current dive and dives that occurred at or before it, never dives that
/// happened afterwards the same day.
void main() {
  late DiveRepository repository;

  // Per-dive OTU contributions, stubbed via profileAnalysisProvider so these
  // tests exercise only the run selection, not the Buhlmann model.
  const earlierDiveOtu = 16.0;
  const laterDiveOtu = 29.0;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  ProfileAnalysis analysisWithOtu(double otu) =>
      ProfileAnalysis.empty().copyWith(o2Exposure: O2Exposure(otu: otu));

  // Built with DateTime.utc because the day math inside otuRunProvider uses
  // DateTime.utc and the repository round-trips timestamps as UTC, so the
  // fixtures are timezone-independent.
  Future<void> createTwoSameDayDives() async {
    await repository.createDive(
      Dive(
        id: 'dive-earlier',
        diveNumber: 43,
        dateTime: DateTime.utc(2025, 9, 8, 9, 19),
      ),
    );
    await repository.createDive(
      Dive(
        id: 'dive-later',
        diveNumber: 44,
        dateTime: DateTime.utc(2025, 9, 8, 11, 24),
      ),
    );
  }

  ProviderContainer buildContainer() {
    final container = ProviderContainer(
      overrides: [
        profileAnalysisProvider(
          'dive-earlier',
        ).overrideWith((ref) async => analysisWithOtu(earlierDiveOtu)),
        profileAnalysisProvider(
          'dive-later',
        ).overrideWith((ref) async => analysisWithOtu(laterDiveOtu)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a dive that is not in the log has a one-day run of nothing', () async {
    final container = buildContainer();

    final run = await container.read(otuRunProvider('gone').future);

    expect(run, const OtuRun.singleDay(0));
  });

  test('a failed lookup fails, rather than reading as a fresh diver', () async {
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(_FailingDiveRepository()),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(otuRunProvider('dive').future),
      throwsA(isA<StateError>()),
    );
  });

  group('otuRunProvider on a single diving day', () {
    test('earliest dive excludes OTU from a later same-day dive', () async {
      await createTwoSameDayDives();
      final container = buildContainer();

      final run = await container.read(otuRunProvider('dive-earlier').future);

      expect(run, const OtuRun.singleDay(earlierDiveOtu));
    });

    test('later dive includes the earlier same-day dive', () async {
      await createTwoSameDayDives();
      final container = buildContainer();

      final run = await container.read(otuRunProvider('dive-later').future);

      expect(run, const OtuRun.singleDay(earlierDiveOtu + laterDiveOtu));
    });
  });

  group('a plan that was never dived (#3924)', () {
    const planOtu = 200.0;
    const realOtu = 16.0;

    ProviderContainer planContainer() {
      final container = ProviderContainer(
        overrides: [
          profileAnalysisProvider(
            'plan',
          ).overrideWith((ref) async => analysisWithOtu(planOtu)),
          profileAnalysisProvider(
            'real',
          ).overrideWith((ref) async => analysisWithOtu(realOtu)),
          profileAnalysisProvider(
            'second-plan',
          ).overrideWith((ref) async => analysisWithOtu(planOtu)),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> createPlan() => repository.createDive(
      Dive(
        id: 'plan',
        dateTime: DateTime.utc(2025, 9, 8, 8),
        runtime: const Duration(minutes: 50),
        isPlanned: true,
      ),
    );

    Future<void> createReal() => repository.createDive(
      Dive(id: 'real', dateTime: DateTime.utc(2025, 9, 8, 11)),
    );

    Future<void> createSecondPlan() => repository.createDive(
      Dive(
        id: 'second-plan',
        dateTime: DateTime.utc(2025, 9, 8, 13),
        isPlanned: true,
      ),
    );

    test('adds nothing to a logged dive\'s residual OTU', () async {
      await createPlan();
      await createReal();
      final container = planContainer();

      final residual = await container.read(residualOtuProvider('real').future);

      expect(residual, 0.0);
    });

    test('adds nothing to a logged dive\'s run', () async {
      await createPlan();
      await createReal();
      final container = planContainer();

      final run = await container.read(otuRunProvider('real').future);

      expect(run.otu, realOtu);
    });

    test('a logged dive overtakes it for a later plan', () async {
      await createPlan();
      await createReal();
      await createSecondPlan();
      final container = planContainer();

      final residual = await container.read(
        residualOtuProvider('second-plan').future,
      );
      final run = await container.read(otuRunProvider('second-plan').future);

      expect(residual, realOtu);
      expect(run.otu, realOtu + planOtu);
    });

    test('still counts toward a later plan the same day', () async {
      await createPlan();
      await createSecondPlan();
      final container = planContainer();

      final residual = await container.read(
        residualOtuProvider('second-plan').future,
      );
      final run = await container.read(otuRunProvider('second-plan').future);

      expect(residual, planOtu);
      expect(run.otu, planOtu + planOtu);
    });
  });

  group('dives that cross midnight', () {
    // 23:30 to 00:20 with 100 OTU. The stubbed analysis has no OTU curve, so
    // the split falls back to elapsed time: 30 of its 50 minutes (60 OTU) on
    // the day it started, 20 minutes (40 OTU) on the next.
    const nightDiveOtu = 100.0;
    const morningDiveOtu = 10.0;

    ProviderContainer nightContainer() {
      final container = ProviderContainer(
        overrides: [
          profileAnalysisProvider(
            'dive-night',
          ).overrideWith((ref) async => analysisWithOtu(nightDiveOtu)),
          profileAnalysisProvider(
            'dive-morning',
          ).overrideWith((ref) async => analysisWithOtu(morningDiveOtu)),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> createNightDive(DateTime start) => repository.createDive(
      Dive(
        id: 'dive-night',
        diveNumber: 1,
        dateTime: start,
        entryTime: start,
        runtime: const Duration(minutes: 50),
      ),
    );

    Future<void> createMorningDive() => repository.createDive(
      Dive(
        id: 'dive-morning',
        diveNumber: 2,
        dateTime: DateTime.utc(2025, 9, 8, 9),
      ),
    );

    test(
      'the next day\'s residual OTU counts the post-midnight part',
      () async {
        await createNightDive(DateTime.utc(2025, 9, 7, 23, 30));
        await createMorningDive();
        final container = nightContainer();

        final residual = await container.read(
          residualOtuProvider('dive-morning').future,
        );

        expect(residual, closeTo(40.0, 1e-9));
      },
    );

    test(
      'the dive itself counts whole on the day it started (#5215 review)',
      () async {
        await createNightDive(DateTime.utc(2025, 9, 7, 23, 30));
        await createMorningDive();
        final container = nightContainer();

        final run = await container.read(otuRunProvider('dive-night').future);

        // Its own Daily row reads start + this dive, not the part after midnight.
        expect(run, const OtuRun.singleDay(nightDiveOtu));
      },
    );

    test('marks both days, so the run counts the whole dive', () async {
      await createNightDive(DateTime.utc(2025, 9, 7, 23, 30));
      await createMorningDive();
      final container = nightContainer();

      final run = await container.read(otuRunProvider('dive-morning').future);

      expect(run.days, 2);
      expect(run.otu, closeTo(nightDiveOtu + morningDiveOtu, 1e-9));
      expect(run.perDay[0], closeTo(60, 1e-9));
      expect(run.perDay[1], closeTo(40 + morningDiveOtu, 1e-9));
      // The day holds the night dive's 20 minutes after midnight, 40 OTU.
      expect(run.dayOtu, closeTo(40 + morningDiveOtu, 1e-9));
    });
  });

  group('runs over several days', () {
    const perDiveOtu = 10.0;

    Future<ProviderContainer> createDives(List<DateTime> starts) async {
      for (final (i, start) in starts.indexed) {
        await repository.createDive(
          Dive(
            id: 'day-$i',
            diveNumber: i + 1,
            dateTime: start,
            entryTime: start,
            runtime: const Duration(minutes: 50),
          ),
        );
      }
      final container = ProviderContainer(
        overrides: [
          for (var i = 0; i < starts.length; i++)
            profileAnalysisProvider(
              'day-$i',
            ).overrideWith((ref) async => analysisWithOtu(perDiveOtu)),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('counts every earlier day that had a dive', () async {
      final container = await createDives([
        DateTime.utc(2025, 9, 6, 9),
        DateTime.utc(2025, 9, 7, 9),
        DateTime.utc(2025, 9, 8, 9),
      ]);

      final run = await container.read(otuRunProvider('day-2').future);

      expect(
        run,
        const OtuRun(otu: 3 * perDiveOtu, days: 3, dayOtu: perDiveOtu),
      );
    });

    test('a day without a dive starts a new run', () async {
      final container = await createDives([
        DateTime.utc(2025, 9, 5, 9),
        DateTime.utc(2025, 9, 7, 9),
        DateTime.utc(2025, 9, 8, 9),
      ]);

      final run = await container.read(otuRunProvider('day-2').future);

      expect(
        run,
        const OtuRun(otu: 2 * perDiveOtu, days: 2, dayOtu: perDiveOtu),
      );
    });

    test('a run longer than REPEX tabulates counts its last days, and a '
        'night dive crossing into them only its part inside', () async {
      // 23:30 to 00:20 the night before the counted days open: 20 of its 50
      // minutes (4 of its 10 OTU) fall inside them.
      final container = await createDives([
        DateTime.utc(2025, 8, 24, 23, 30),
        for (var d = 0; d < OtuRun.maxDays; d++)
          DateTime.utc(2025, 8, 25 + d, 9),
      ]);

      final run = await container.read(
        otuRunProvider('day-${OtuRun.maxDays}').future,
      );

      expect(run.days, OtuRun.maxDays);
      expect(run.startedEarlier, isTrue);
      expect(run.otu, closeTo(4 + OtuRun.maxDays * perDiveOtu, 1e-9));
    });
  });
}

/// A repository whose lookup fails, to prove the run reports the failure.
class _FailingDiveRepository extends Fake implements DiveRepository {
  @override
  Stream<void> watchDivesChanges() => const Stream.empty();

  @override
  Future<DiveTimes?> getDiveTimes(String id) async =>
      throw StateError('simulated database failure');
}
