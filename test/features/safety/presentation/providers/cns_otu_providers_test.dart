import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/providers/esot_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/domain/entities/cns_otu_snapshot.dart';
import 'package:submersion/features/safety/presentation/providers/cns_otu_providers.dart';

import '../../../../helpers/dst_transition.dart';
import '../../../../helpers/mock_providers.dart';

/// Fake repository that fails if the lookup is ever run, so the test can
/// prove the provider short-circuits before touching the database.
class _NoQueryDiveRepository extends Fake implements DiveRepository {
  @override
  Stream<void> watchDivesChanges() => const Stream.empty();

  @override
  Future<DiveTimes?> getMostRecentDiveTimes({
    required String? diverId,
    required DateTime notAfter,
  }) async {
    throw StateError(
      'getMostRecentDiveTimes must not run without an active diver',
    );
  }
}

/// Fake repository returning a fixed most-recent dive for the active diver,
/// plus whatever dives fall in a queried weekly range.
class _StubDiveRepository extends Fake implements DiveRepository {
  final DiveTimes? lastDive;
  final List<DiveTimes> weekDives;
  String? queriedDiverId;
  int lastDiveQueries = 0;
  ({DateTime start, DateTime end, String? diverId})? weeklyRangeQueried;

  _StubDiveRepository(this.lastDive, {this.weekDives = const []});

  @override
  Stream<void> watchDivesChanges() => const Stream.empty();

  @override
  Future<DiveTimes?> getMostRecentDiveTimes({
    required String? diverId,
    required DateTime notAfter,
  }) async {
    queriedDiverId = diverId;
    lastDiveQueries++;
    return lastDive;
  }

  @override
  Future<List<DiveTimes>> getExecutedDiveTimesInRange(
    DateTime start,
    DateTime end, {
    required String diverId,
  }) async {
    weeklyRangeQueried = (start: start, end: end, diverId: diverId);
    return weekDives;
  }
}

/// Fake repository whose most-recent-dive lookup fails, to prove the
/// provider's own Future fails rather than quietly returning null.
class _FailingDiveRepository extends Fake implements DiveRepository {
  @override
  Stream<void> watchDivesChanges() => const Stream.empty();

  @override
  Future<DiveTimes?> getMostRecentDiveTimes({
    required String? diverId,
    required DateTime notAfter,
  }) async {
    throw StateError('simulated database failure');
  }
}

void main() {
  test('returns null without querying dives when no diver is active', () async {
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(_NoQueryDiveRepository()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
      ],
    );
    addTearDown(container.dispose);

    final snapshot = await container.read(cnsOtuSnapshotProvider.future);
    expect(snapshot, isNull);
  });

  test('returns null when the diver has no executed dive on record', () async {
    final diverNotifier = MockCurrentDiverIdNotifier();
    diverNotifier.setCurrentDiver('diver-1');
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(_StubDiveRepository(null)),
        currentDiverIdProvider.overrideWith((ref) => diverNotifier),
      ],
    );
    addTearDown(container.dispose);

    final snapshot = await container.read(cnsOtuSnapshotProvider.future);
    expect(snapshot, isNull);
  });

  test('a repository failure fails this provider\'s Future, rather than being '
      'swallowed into a false "no dive" null', () async {
    final diverNotifier = MockCurrentDiverIdNotifier();
    diverNotifier.setCurrentDiver('diver-1');
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(_FailingDiveRepository()),
        currentDiverIdProvider.overrideWith((ref) => diverNotifier),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(cnsOtuSnapshotProvider.future),
      throwsA(isA<StateError>()),
    );
  });

  // The totals are anchored to now, so every read below runs under a fixed
  // clock. Reading the real clock here raced the provider's own read: in a
  // bundled CI run this file registers before midnight and runs after it,
  // and the fixtures land on the wrong day. Pinned five minutes past
  // midnight, the edge where that happened.
  final fixedNow = DateTime(2026, 6, 15, 0, 5);
  final today = DateTime.utc(fixedNow.year, fixedNow.month, fixedNow.day);

  Future<CnsOtuSnapshot?> snapshotOf(ProviderContainer container) => withClock(
    Clock.fixed(fixedNow),
    () => container.read(cnsOtuSnapshotProvider.future),
  );

  ProviderContainer containerFor(
    _StubDiveRepository repo,
    Map<String, O2Exposure?> exposures,
  ) {
    final diverNotifier = MockCurrentDiverIdNotifier();
    diverNotifier.setCurrentDiver('diver-1');
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(repo),
        currentDiverIdProvider.overrideWith((ref) => diverNotifier),
        profileAnalysisProvider.overrideWith((ref, diveId) async {
          final exposure = exposures[diveId];
          return exposure == null
              ? null
              : ProfileAnalysis.empty().copyWith(o2Exposure: exposure);
        }),
        diveProvider.overrideWith((ref, diveId) async => null),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  // The totals only move when this provider reruns, and the day that loses an
  // hour reaches midnight an hour sooner than its clock digits say.
  test('refetches at the real local midnight of a spring-forward day', () {
    final change = dstTransition(forward: true)!.toLocal();
    final start = DateTime(change.year, change.month, change.day, 0, 30);
    final midnight = DateTime(change.year, change.month, change.day + 1);

    fakeAsync((async) {
      final repo = _StubDiveRepository(null);
      final container = containerFor(repo, const {});
      final subscription = container.listen(cnsOtuSnapshotProvider, (_, _) {});
      addTearDown(subscription.close);
      async.flushMicrotasks();
      expect(repo.lastDiveQueries, 1);

      async.elapse(midnight.difference(start) - const Duration(minutes: 1));
      expect(repo.lastDiveQueries, 1, reason: 'still the same local day');

      async.elapse(const Duration(minutes: 2));
      expect(repo.lastDiveQueries, 2, reason: 'the local day has changed');
    }, initialTime: start);
  }, skip: zoneHasNoDst);

  test('builds a snapshot from the most recent dive\'s analysis and sums OTU '
      'across the run of diving days it ends (#5215)', () async {
    final yesterday = today.subtract(const Duration(days: 1));
    final lastDiveEnd = yesterday.add(const Duration(hours: 12));
    final dayBefore = DiveTimes(
      id: 'dive-0',
      dateTime: today.subtract(const Duration(days: 2, hours: -9)),
    );
    final lastDive = DiveTimes(
      id: 'dive-1',
      dateTime: yesterday.add(const Duration(hours: 10)),
      entryTime: yesterday.add(const Duration(hours: 10)),
      exitTime: lastDiveEnd,
    );
    final repo = _StubDiveRepository(
      lastDive,
      // A real getExecutedDiveTimesInRange query returns every dive in the
      // window, including the last dive itself, not just earlier ones.
      weekDives: [dayBefore, lastDive],
    );
    const exposure = O2Exposure(cnsEnd: 42.0, otu: 15.0, otuStart: 5.0);
    final container = containerFor(repo, {
      'dive-1': exposure,
      'dive-0': const O2Exposure(otu: 80.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot, isNotNull);
    expect(snapshot!.lastDiveId, 'dive-1');
    expect(snapshot.lastDiveEnd, fromWallClockUtc(lastDiveEnd).toUtc());
    expect(snapshot.cnsAtDiveEnd, 42.0);
    expect(snapshot.exposure?.otu, exposure.otu);
    // 15 (dive-1) + 80 (dive-0) over two diving days, going on into today
    // with nothing dived yet.
    expect(snapshot.otuRun, const OtuRun(otu: 95.0, days: 3, dayOtu: 0));
    // The last diving day, not today: the run ends a whole day after it.
    expect(snapshot.otuRunLastDay, yesterday);
    expect(repo.queriedDiverId, 'diver-1');
    expect(repo.weeklyRangeQueried?.diverId, 'diver-1');
  });

  test(
    'a day without a dive before the last diving day ends the run',
    () async {
      final yesterday = today.subtract(const Duration(days: 1));
      final beforeTheGap = DiveTimes(
        id: 'dive-0',
        dateTime: today.subtract(const Duration(days: 3, hours: -9)),
      );
      final lastDive = DiveTimes(
        id: 'dive-1',
        dateTime: yesterday.add(const Duration(hours: 10)),
      );
      final repo = _StubDiveRepository(
        lastDive,
        weekDives: [beforeTheGap, lastDive],
      );
      final container = containerFor(repo, {
        'dive-1': const O2Exposure(otu: 15.0),
        'dive-0': const O2Exposure(otu: 80.0),
      });

      final snapshot = await snapshotOf(container);
      expect(snapshot!.otuRun, const OtuRun(otu: 15.0, days: 2, dayOtu: 0));
    },
  );

  test('a dive surfacing exactly at midnight ends on the day before', () async {
    // 22:30 two days ago to 00:00 yesterday: its last day is two days ago,
    // and yesterday had no dive.
    final entry = today
        .subtract(const Duration(days: 2))
        .add(const Duration(hours: 22, minutes: 30));
    final lastDive = DiveTimes(
      id: 'dive-1',
      dateTime: entry,
      entryTime: entry,
      exitTime: today.subtract(const Duration(days: 1)),
    );
    final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
    final container = containerFor(repo, {
      'dive-1': const O2Exposure(otu: 15.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot!.otuRun, isNull);
  });

  test('no run once a whole day without a dive has passed', () async {
    final lastDive = DiveTimes(
      id: 'dive-1',
      dateTime: today.subtract(const Duration(days: 2, hours: -10)),
    );
    final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
    final container = containerFor(repo, {
      'dive-1': const O2Exposure(otu: 15.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot!.otuRun, isNull);
    expect(repo.weeklyRangeQueried, isNull);
  });

  test(
    'falls back to entryTime + runtime when the dive has no exitTime',
    () async {
      final entryTime = today.subtract(const Duration(hours: 14));
      final repo = _StubDiveRepository(
        DiveTimes(
          id: 'dive-2',
          dateTime: entryTime,
          entryTime: entryTime,
          runtime: const Duration(minutes: 40),
        ),
      );
      final container = containerFor(repo, {
        'dive-2': const O2Exposure(cnsEnd: 10.0),
      });

      final snapshot = await snapshotOf(container);
      expect(
        snapshot!.lastDiveEnd,
        fromWallClockUtc(entryTime).toUtc().add(const Duration(minutes: 40)),
      );
    },
  );

  // Added to clock digits, the runtime would land an hour from the real end:
  // in New York 01:30 EST plus 90 minutes is 04:00 EDT, not 03:00.
  test('adds the runtime in real time when it spans a DST change', () async {
    final change = dstTransition(forward: true)!;
    final entry = asWallClockUtc(
      change.subtract(const Duration(minutes: 30)).toLocal(),
    );
    final repo = _StubDiveRepository(
      DiveTimes(
        id: 'dive-2',
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 90),
      ),
    );
    final container = containerFor(repo, {
      'dive-2': const O2Exposure(cnsEnd: 10.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot!.lastDiveEnd, change.add(const Duration(hours: 1)));
  }, skip: zoneHasNoDst);

  test('the run skips a dive that starts after now', () async {
    final lastDive = DiveTimes(
      id: 'dive-1',
      dateTime: today.subtract(const Duration(hours: 14)),
    );
    // Still inside the queried window (which runs to the end of today), but
    // later than now: its OTU has not been accrued yet.
    final notYetDived = DiveTimes(
      id: 'dive-later',
      dateTime: DateTime.utc(9999, 1, 1),
    );
    final repo = _StubDiveRepository(
      lastDive,
      weekDives: [notYetDived, lastDive],
    );
    final container = containerFor(repo, {
      'dive-1': const O2Exposure(otu: 15.0),
      'dive-later': const O2Exposure(otu: 200.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot!.otuRun?.otu, 15.0);
  });

  test(
    'a last dive that crossed midnight marks both days and counts in full',
    () async {
      // 23:30 to 00:20 with 100 OTU; no OTU curve on the stub, so the split
      // follows elapsed time: 20 of its 50 minutes fell on today.
      final start = today.subtract(const Duration(minutes: 30));
      final lastDive = DiveTimes(
        id: 'dive-night',
        dateTime: start,
        entryTime: start,
        runtime: const Duration(minutes: 50),
      );
      final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
      final container = containerFor(repo, {
        'dive-night': const O2Exposure(otu: 100.0),
      });

      final snapshot = await snapshotOf(container);
      expect(snapshot!.otuRun?.days, 2);
      expect(snapshot.otuRun?.otu, closeTo(100.0, 1e-9));
      expect(snapshot.otuRunLastDay, today);
    },
  );

  group('ESOT (#5254)', () {
    final lastDive = DiveTimes(
      id: 'dive-1',
      dateTime: today.add(const Duration(minutes: -60)),
    );
    final atEnd = EsotStatus(
      esot: 180,
      start: EsotDose.zero,
      end: const EsotDose(dose: 180, exposureHours: 1),
      run: EsotRun(countedDays: [today], highestDose: 180),
    );

    ProviderContainer withEsot(Future<EsotStatus?> Function() status) {
      final diverNotifier = MockCurrentDiverIdNotifier();
      diverNotifier.setCurrentDiver('diver-1');
      final container = ProviderContainer(
        overrides: [
          diveRepositoryProvider.overrideWithValue(
            _StubDiveRepository(lastDive, weekDives: [lastDive]),
          ),
          currentDiverIdProvider.overrideWith((ref) => diverNotifier),
          profileAnalysisProvider.overrideWith(
            (ref, diveId) async => ProfileAnalysis.empty().copyWith(
              o2Exposure: const O2Exposure(cnsEnd: 30),
            ),
          ),
          diveProvider.overrideWith((ref, diveId) async => null),
          esotStatusProvider.overrideWith((ref, diveId) => status()),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('carries the last dive\'s ESOT status', () async {
      final snapshot = await snapshotOf(withEsot(() async => atEnd));
      expect(snapshot!.esot, atEnd);
    });

    test('a failed ESOT read leaves ESOT out and keeps CNS', () async {
      final snapshot = await snapshotOf(
        withEsot(() async => throw StateError('simulated failure')),
      );
      expect(snapshot, isNotNull);
      expect(snapshot!.esot, isNull);
      expect(snapshot.cnsAtDiveEnd, 30);
    });
  });

  test('a last dive with no analysis still yields a snapshot, with unknown '
      'exposure and the totals of the dives that have one', () async {
    final earlier = DiveTimes(
      id: 'dive-0',
      dateTime: today.subtract(const Duration(days: 2)),
    );
    final lastDive = DiveTimes(
      id: 'dive-3',
      dateTime: today.subtract(const Duration(hours: 14)),
    );
    final repo = _StubDiveRepository(lastDive, weekDives: [earlier, lastDive]);
    final container = containerFor(repo, {
      'dive-0': const O2Exposure(otu: 80.0),
    });

    final snapshot = await snapshotOf(container);
    expect(snapshot, isNotNull);
    expect(snapshot!.lastDiveId, 'dive-3');
    expect(snapshot.hasProfile, isFalse);
    expect(snapshot.exposure, isNull);
    expect(snapshot.otuRun, const OtuRun(otu: 80.0, days: 3, dayOtu: 0));
  });

  group('endOfDiveCompartments', () {
    ProviderContainer containerForAnalysis(
      _StubDiveRepository repo,
      ProfileAnalysis? analysis, {
      Dive? dive,
    }) {
      final diverNotifier = MockCurrentDiverIdNotifier();
      diverNotifier.setCurrentDiver('diver-1');
      final container = ProviderContainer(
        overrides: [
          diveRepositoryProvider.overrideWithValue(repo),
          currentDiverIdProvider.overrideWith((ref) => diverNotifier),
          profileAnalysisProvider.overrideWith((ref, diveId) async {
            return diveId == repo.lastDive?.id ? analysis : null;
          }),
          diveProvider.overrideWith(
            (ref, diveId) async => diveId == dive?.id ? dive : null,
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('taken from the last dive\'s own end-of-dive deco status', () async {
      final lastDive = DiveTimes(
        id: 'dive-1',
        dateTime: today.subtract(const Duration(hours: 2)),
      );
      final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);

      final algorithm = BuhlmannAlgorithm();
      final midDiveStatus = algorithm.getDecoStatus(currentDepth: 30);
      algorithm.calculateSegment(
        depthMeters: 30,
        durationSeconds: 10 * 60,
        fN2: airN2Fraction,
        fHe: 0.0,
      );
      // A later, more loaded status than the dive's first sample, so the
      // test actually distinguishes "the last one" from "any one".
      final endOfDiveStatus = algorithm.getDecoStatus(currentDepth: 30);
      final analysis = ProfileAnalysis.empty().copyWith(
        o2Exposure: const O2Exposure(cnsEnd: 10.0),
        decoStatuses: [midDiveStatus, endOfDiveStatus],
      );
      final container = containerForAnalysis(repo, analysis);

      final snapshot = await snapshotOf(container);
      expect(snapshot, isNotNull);
      expect(snapshot!.endOfDiveCompartments, endOfDiveStatus.compartments);
      expect(snapshot.endOfDiveCompartments, isNot(midDiveStatus.compartments));
    });

    test(
      'null when the last dive\'s analysis has no deco statuses (gauge mode, '
      'or a rebreather dive with gas segments withheld)',
      () async {
        final lastDive = DiveTimes(
          id: 'dive-1',
          dateTime: today.subtract(const Duration(hours: 2)),
        );
        final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
        // A real exposure (not zero/null), but no deco statuses -- exactly
        // the gauge-mode/withheld-rebreather shape in
        // ProfileAnalysisService.
        final analysis = ProfileAnalysis.empty().copyWith(
          o2Exposure: const O2Exposure(cnsEnd: 10.0, otu: 5.0),
        );
        final container = containerForAnalysis(repo, analysis);

        final snapshot = await snapshotOf(container);
        expect(snapshot, isNotNull);
        expect(snapshot!.exposure, isNotNull);
        expect(snapshot.endOfDiveCompartments, isNull);
      },
    );

    test('null when the last dive has no analysis at all', () async {
      final lastDive = DiveTimes(
        id: 'dive-1',
        dateTime: today.subtract(const Duration(hours: 2)),
      );
      final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
      final container = containerForAnalysis(repo, null);

      final snapshot = await snapshotOf(container);
      expect(snapshot, isNotNull);
      expect(snapshot!.exposure, isNull);
      expect(snapshot.endOfDiveCompartments, isNull);
    });

    test('surface environment comes from the last dive\'s site conditions, '
        'and falls back to the standard surface without a dive row', () async {
      final lastDive = DiveTimes(
        id: 'dive-1',
        dateTime: today.subtract(const Duration(hours: 2)),
      );
      final repo = _StubDiveRepository(lastDive, weekDives: [lastDive]);
      final analysis = ProfileAnalysis.empty().copyWith(
        o2Exposure: const O2Exposure(cnsEnd: 10.0),
      );

      final altitudeDive = Dive(
        id: 'dive-1',
        dateTime: lastDive.dateTime,
        altitude: 2000,
      );
      final atAltitude = await snapshotOf(
        containerForAnalysis(repo, analysis, dive: altitudeDive),
      );
      expect(
        atAltitude!.surfaceEnvironment,
        DiveEnvironment.forConditions(altitudeMeters: 2000),
      );
      expect(atAltitude.surfaceEnvironment.surfacePressureBar, lessThan(0.9));

      final withoutDive = await snapshotOf(
        containerForAnalysis(repo, analysis),
      );
      expect(withoutDive!.surfaceEnvironment, DiveEnvironment.standard);
    });
  });
}
