import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/await_future.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_analysis_release.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_run.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_sweep.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A write to any dive invalidates every dive's analysis. A long
/// decompression dive takes longer to analyse than a sync or an import leaves
/// between two writes, so an analysis that started over on each of them never
/// finished, and the safety review waiting on it hung (#6050).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  // Past the tick's debounce, and the rebuild it starts.
  final settle = DiveRepository.changeTickDebounce * 2;

  Future<void> insertDive(String id, DateTime at) async {
    final entry = at.millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diverId: const Value('diver-a'),
            diveDateTime: Value(entry),
            entryTime: Value(entry),
            exitTime: Value(entry + const Duration(minutes: 11).inMilliseconds),
            createdAt: Value(entry),
            updatedAt: Value(entry),
          ),
        );
    final depths = <double>[0, 10, 20, 30, 30, 30, 20, 10, 6, 6, 3, 0];
    await ProfileSeriesRepository().insertSeries(
      diveId: id,
      samples: [
        for (var s = 0; s < depths.length; s++)
          ProfileSample(timestamp: s * 60, depth: depths[s]),
      ],
    );
  }

  Future<void> writeNotes(String id, String notes) => (db.update(
    db.dives,
  )..where((t) => t.id.equals(id))).write(DivesCompanion(notes: Value(notes)));

  setUp(() async {
    db = await setUpTestDatabase();
    final created = DateTime.utc(2026, 6).millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('diver-a'),
            name: const Value('Diver A'),
            createdAt: Value(created),
            updatedAt: Value(created),
          ),
        );
    // Two dives of one day, the second reading the first's residual load, and
    // one a month later that neither reads.
    await insertDive('first', DateTime.utc(2026, 6, 1, 9));
    await insertDive('second', DateTime.utc(2026, 6, 1, 12));
    await insertDive('unrelated', DateTime.utc(2026, 7, 1, 9));
  });

  tearDown(() => tearDownTestDatabase());

  /// The dives analysed, in order, one entry per run. [holdAt] keeps that
  /// dive's runs, from the [holdFrom]th on, from finishing until [gate]
  /// completes. [inputs] collects what each run was given.
  (ProviderContainer, List<String>) makeContainer({
    required String holdAt,
    required Completer<void> gate,
    required Completer<void> started,
    int holdFrom = 1,
    List<ProfileAnalysisInput>? inputs,
    MetricDataSource? cnsSource,
  }) {
    final runs = <String>[];
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisRunProvider.overrideWithValue((input) async {
          runs.add(input.diveId);
          inputs?.add(input);
          if (input.diveId == holdAt &&
              runs.where((id) => id == holdAt).length >= holdFrom) {
            if (!started.isCompleted) started.complete();
            await gate.future;
          }
          return runProfileAnalysis(input);
        }),
      ],
    );
    addTearDown(container.dispose);
    if (cnsSource != null) {
      container.read(settingsProvider.notifier).setDefaultCnsSource(cnsSource);
    }
    return (container, runs);
  }

  test('a write to another dive does not start a running analysis '
      'over', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );

    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true);
    await started.future;
    for (var i = 0; i < 2; i++) {
      await writeNotes('unrelated', 'note $i');
      await Future<void>.delayed(settle);
    }
    expect(runs, ['first']);

    gate.complete();
    expect((await sweep).swept, 1);
    expect(runs, ['first']);
  });

  test('a write does not analyse the dives before it again either', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'second',
      gate: gate,
      started: started,
    );

    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first', 'second'], recompute: true);
    await started.future;
    for (var i = 0; i < 3; i++) {
      await writeNotes('unrelated', 'note $i');
      await Future<void>.delayed(settle);
    }
    gate.complete();

    expect((await sweep).swept, 2);
    expect(runs, ['first', 'second']);
  });

  test('the end of a cancelled sweep does not start over the analysis an '
      'open page reads', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );

    var cancelled = false;
    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true, isCancelled: () => cancelled);
    await started.future;
    cancelled = true;
    expect((await sweep).cancelled, isTrue);

    // The dive's page opens while the dive the sweep left is still analysed.
    final page = container.listen(profileAnalysisProvider('first'), (_, _) {});
    addTearDown(page.close);
    gate.complete();
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('first')).value, isNotNull);
    expect(runs, ['first']);
  });

  test('a sweep started after a cancelled one reuses the dive it '
      'left', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );
    final sweeps = container.read(safetyReviewSweepProvider);

    var cancelled = false;
    final left = sweeps.run(
      diveIds: ['first', 'second'],
      recompute: true,
      isCancelled: () => cancelled,
    );
    await started.future;
    cancelled = true;
    expect((await left).cancelled, isTrue);

    final again = sweeps.run(diveIds: ['first', 'second'], recompute: true);
    await pumpEventQueue();
    gate.complete();

    expect((await again).swept, 2);
    expect(runs, ['first', 'second']);
  });

  test('the end of a cancelled sweep keeps the dives an open page builds '
      'on', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'second',
      gate: gate,
      started: started,
    );

    var cancelled = false;
    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first', 'second'],
          recompute: true,
          isCancelled: () => cancelled,
        );
    await started.future;
    cancelled = true;
    expect((await sweep).cancelled, isTrue);

    // The page reads the second dive, which carries the first's residual load.
    final page = container.listen(profileAnalysisProvider('second'), (_, _) {});
    addTearDown(page.close);
    gate.complete();
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('second')).value, isNotNull);
    expect(runs, ['first', 'second']);
  });

  test('the end of a cancelled sweep keeps the dive a later dive\'s page '
      'builds on', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );

    var cancelled = false;
    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true, isCancelled: () => cancelled);
    await started.future;
    cancelled = true;
    expect((await sweep).cancelled, isTrue);

    // Not the dive the sweep left, but one that carries its residual load.
    final page = container.listen(profileAnalysisProvider('second'), (_, _) {});
    addTearDown(page.close);
    gate.complete();
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('second')).value, isNotNull);
    expect(runs, ['first', 'second']);
  });

  test('a sweep leaves a dive whose page opened during it alone', () async {
    final gate = Completer<void>()..complete();
    final (container, runs) = makeContainer(
      holdAt: 'none',
      gate: gate,
      started: Completer<void>(),
    );

    await container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first', 'second'],
          recompute: true,
          onProgress: (done, _) {
            if (done != 2) return;
            final page = container.listen(
              profileAnalysisProvider('second'),
              (_, _) {},
            );
            addTearDown(page.close);
          },
        );
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('second')).value, isNotNull);
    expect(runs, ['first', 'second']);
  });

  test('a sweep leaves a gauge dive whose page opened during it '
      'alone', () async {
    await (db.update(db.dives)..where((t) => t.id.equals('second'))).write(
      const DivesCompanion(diveMode: Value('gauge')),
    );
    final (container, runs) = makeContainer(
      holdAt: 'none',
      gate: Completer<void>(),
      started: Completer<void>(),
    );

    await container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first', 'second'],
          recompute: true,
          onProgress: (done, _) {
            if (done != 2) return;
            final page = container.listen(
              profileAnalysisProvider('second'),
              (_, _) {},
            );
            addTearDown(page.close);
          },
        );
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('second')).value, isNotNull);
    // A gauge dive has no gas to analyse, but it carries the CNS of the dive
    // before it, which rebuilding it would analyse again.
    expect(runs, ['first']);
  });

  test('a release leaves a dive alone while its page rebuilds', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      holdFrom: 2,
      gate: gate,
      started: started,
    );
    final ref = container.read(Provider<Ref>((ref) => ref));

    final page = container.listen(profileAnalysisProvider('second'), (_, _) {});
    addTearDown(page.close);
    await container.read(profileAnalysisProvider('second').future);
    releaseDiveAnalysis(ref, 'first');

    // The write rebuilds the page's analysis, which waits for the first
    // dive's before it gets to its own.
    await writeNotes('unrelated', 'note');
    await started.future;
    releaseDiveAnalysis(ref, 'second');
    gate.complete();
    await Future<void>.delayed(settle);

    expect(container.read(profileAnalysisProvider('second')).value, isNotNull);
    expect(runs, ['first', 'second', 'first']);
  });

  test('a cancelled sweep stops following the dive it left', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );
    final ref = container.read(Provider<Ref>((ref) => ref));

    var cancelled = false;
    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true, isCancelled: () => cancelled);
    await started.future;
    cancelled = true;
    expect((await sweep).cancelled, isTrue);
    expect(isDiveAnalysisInUse(ref, 'first'), isFalse);

    // Nobody waits for this dive any more, so its new input is not analysed
    // until the next sweep, which must not grade the old one.
    await (db.update(db.dives)..where((t) => t.id.equals('first'))).write(
      const DivesCompanion(
        gradientFactorLow: Value(20),
        gradientFactorHigh: Value(60),
      ),
    );
    await Future<void>.delayed(settle);
    gate.complete();
    await Future<void>.delayed(settle);
    expect(runs, ['first']);

    var graded = 0;
    await container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first'],
          recompute: true,
          onProgress: (done, _) {
            if (done == 1) graded = runs.length;
          },
        );
    expect(graded, 2, reason: 'the sweep moved on with the old analysis');
  });

  test('a sweep grades new data for a dive whose page reads only its '
      'profiles', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );

    var cancelled = false;
    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true, isCancelled: () => cancelled);
    await started.future;
    cancelled = true;
    expect((await sweep).cancelled, isTrue);

    // The profile editor reads the profiles and not the analysis, so nothing
    // has the analysis the sweep left follow this change.
    final page = container.listen(sourceProfilesProvider('first'), (_, _) {});
    addTearDown(page.close);
    await (db.update(db.dives)..where((t) => t.id.equals('first'))).write(
      const DivesCompanion(
        gradientFactorLow: Value(20),
        gradientFactorHigh: Value(60),
      ),
    );
    await Future<void>.delayed(settle);
    gate.complete();
    await Future<void>.delayed(settle);
    expect(runs, ['first']);

    var graded = 0;
    await container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first'],
          recompute: true,
          onProgress: (done, _) {
            if (done == 1) graded = runs.length;
          },
        );
    expect(graded, 2, reason: 'the sweep moved on with the old analysis');
  });

  // Which of a held dive's providers is read first depends on the source.
  for (final cnsSource in MetricDataSource.values) {
    test('a dive is graded on the new data of the held dives before it '
        '(${cnsSource.name} CNS)', () async {
      await insertDive('third', DateTime.utc(2026, 6, 1, 15));
      final gate = Completer<void>();
      final started = Completer<void>();
      final inputs = <ProfileAnalysisInput>[];
      final (container, runs) = makeContainer(
        holdAt: 'third',
        gate: gate,
        started: started,
        inputs: inputs,
        cnsSource: cnsSource,
      );

      // Cancelled during the third dive, so the two before stay held, unread.
      var cancelled = false;
      final sweep = container
          .read(safetyReviewSweepProvider)
          .run(
            diveIds: ['first', 'second', 'third'],
            recompute: true,
            isCancelled: () => cancelled,
          );
      await started.future;
      cancelled = true;
      expect((await sweep).cancelled, isTrue);
      gate.complete();
      await Future<void>.delayed(settle);

      // More oxygen and some helium: the dives after it start with another
      // CNS and other tissues.
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('trimix'),
              diveId: Value('first'),
              o2Percent: Value(32),
              hePercent: Value(35),
            ),
          );
      await Future<void>.delayed(settle);
      expect(runs, ['first', 'second', 'third']);

      await container
          .read(safetyReviewSweepProvider)
          .run(diveIds: ['third'], recompute: true);
      expect(runs.skip(3), ['first', 'second', 'third']);

      final fresh = <ProfileAnalysisInput>[];
      final (reopened, _) = makeContainer(
        holdAt: 'none',
        gate: Completer<void>(),
        started: Completer<void>(),
        inputs: fresh,
        cnsSource: cnsSource,
      );
      await reopened
          .read(safetyReviewSweepProvider)
          .run(diveIds: ['third'], recompute: true);
      expect(inputs.last.diveId, 'third');
      expect(inputs.last.startCns, fresh.last.startCns);
      expect(inputs.last, fresh.last);
    });
  }

  /// Gives 'first' a second computer, whose samples run a metre deeper.
  Future<void> addSecondComputer() async {
    final now = DateTime.utc(2026, 6);
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'computer-b',
            name: 'Computer B',
            createdAt: now.millisecondsSinceEpoch,
            updatedAt: now.millisecondsSinceEpoch,
          ),
        );
    for (final (id, computerId) in [
      ('source-a', null),
      ('source-b', 'computer-b'),
    ]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: id,
              diveId: 'first',
              computerId: Value(computerId),
              isPrimary: Value(computerId == null),
              importedAt: now,
              createdAt: now,
            ),
          );
    }
    await ProfileSeriesRepository().insertSeries(
      diveId: 'first',
      computerId: 'computer-b',
      sourceId: 'source-b',
      isPrimary: false,
      samples: [
        for (final (s, depth) in [
          0.0,
          11.0,
          21.0,
          31.0,
          31.0,
          11.0,
          0.0,
        ].indexed)
          ProfileSample(timestamp: s * 60, depth: depth),
      ],
    );
  }

  test('a sweep does not analyse the second computer an open page shows '
      'again', () async {
    await addSecondComputer();
    final inputs = <ProfileAnalysisInput>[];
    final (container, _) = makeContainer(
      holdAt: 'none',
      gate: Completer<void>(),
      started: Completer<void>(),
      inputs: inputs,
    );
    int secondRuns() => inputs.where((i) => i.depths.contains(31)).length;

    final page = container.listen(
      sourceProfileAnalysisProvider((diveId: 'first', sourceId: 'source-b')),
      (_, _) {},
    );
    addTearDown(page.close);
    await Future<void>.delayed(settle);
    expect(page.read().value, isNotNull);
    expect(secondRuns(), 1);

    await container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true);
    await Future<void>.delayed(settle);
    expect(page.read().value, isNotNull);
    expect(secondRuns(), 1);
  });

  test('a sweep grades new data for a dive whose page shows its second '
      'computer', () async {
    await addSecondComputer();
    final inputs = <ProfileAnalysisInput>[];
    final (container, _) = makeContainer(
      holdAt: 'none',
      gate: Completer<void>(),
      started: Completer<void>(),
      inputs: inputs,
    );
    // The dive's own analysis, held without a reader.
    await container.awaitFuture(profileAnalysisProvider('first').future);
    List<double> gradedGfLow() => [
      for (final input in inputs)
        if (!input.depths.contains(31)) input.gfLow,
    ];
    expect(gradedGfLow(), hasLength(1));

    final page = container.listen(
      sourceProfileAnalysisProvider((diveId: 'first', sourceId: 'source-b')),
      (_, _) {},
    );
    addTearDown(page.close);
    await Future<void>.delayed(settle);
    await (db.update(db.dives)..where((t) => t.id.equals('first'))).write(
      const DivesCompanion(
        gradientFactorLow: Value(20),
        gradientFactorHigh: Value(60),
      ),
    );
    await Future<void>.delayed(settle);
    expect(gradedGfLow(), hasLength(1));

    var graded = <double>[];
    await container
        .read(safetyReviewSweepProvider)
        .run(
          diveIds: ['first'],
          recompute: true,
          onProgress: (done, _) {
            if (done == 1) graded = gradedGfLow();
          },
        );
    expect(graded, hasLength(2), reason: 'graded on the old analysis');
    expect(graded.last, 0.2);
  });

  // A page reads some of these on their own, before or without the analysis.
  final inputs = <String, ProviderListenable<AsyncValue<Object?>>>{
    'analysisDiveProvider': analysisDiveProvider('first'),
    'diveAnalysisSeriesProvider': diveAnalysisSeriesProvider('first'),
    'sourceProfilesProvider': sourceProfilesProvider('first'),
    'diveDataSourcesProvider': diveDataSourcesProvider('first'),
    'safetyReviewProvider': safetyReviewProvider('first'),
  };
  for (final MapEntry(key: name, value: provider) in inputs.entries) {
    test('a release does not reload $name under its reader', () async {
      final (container, _) = makeContainer(
        holdAt: 'none',
        gate: Completer<void>(),
        started: Completer<void>(),
      );
      final ref = container.read(Provider<Ref>((ref) => ref));
      var changes = 0;
      final page = container.listen(provider, (_, _) => changes++);
      addTearDown(page.close);
      await Future<void>.delayed(settle);
      expect(page.read().hasValue, isTrue);
      changes = 0;

      expect(isDiveAnalysisInUse(ref, 'first'), isTrue);
      releaseDiveAnalysis(ref, 'first');
      await Future<void>.delayed(settle);
      expect(changes, 0);

      page.close();
      expect(isDiveAnalysisInUse(ref, 'first'), isFalse);
    });
  }

  test('a change to the dive itself is analysed', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final (container, runs) = makeContainer(
      holdAt: 'first',
      gate: gate,
      started: started,
    );

    final sweep = container
        .read(safetyReviewSweepProvider)
        .run(diveIds: ['first'], recompute: true);
    await started.future;
    await (db.update(db.dives)..where((t) => t.id.equals('first'))).write(
      const DivesCompanion(
        gradientFactorLow: Value(20),
        gradientFactorHigh: Value(60),
      ),
    );
    await Future<void>.delayed(settle);
    gate.complete();

    expect((await sweep).swept, 1);
    expect(runs, ['first', 'first']);
  });
}
