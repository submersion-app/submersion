import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/gas_sharing_inputs_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/analysis_settings_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_sweep.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../domain/services/safety_review_fixtures.dart';

/// Records every review handed to it, so the sweep's coverage can be asserted
/// without inspecting the database.
class _RecordingRepo extends SafetyFindingsRepository {
  final saved = <String>[];

  @override
  Future<SafetyReview?> getReview(String diveId) async => null;

  @override
  Future<SafetyReview> saveReview(SafetyReview review) async {
    saved.add(review.diveId);
    return review;
  }
}

/// Holds one review per dive in memory, so a sweep can be seeded with a
/// review that already passes the "is current" check.
class _StoringRepo extends SafetyFindingsRepository {
  final stored = <String, SafetyReview>{};

  @override
  Future<SafetyReview?> getReview(String diveId) async => stored[diveId];

  @override
  Future<SafetyReview> saveReview(SafetyReview review) async {
    stored[review.diveId] = review;
    return review;
  }
}

/// A review of [diveId] carrying only a missed-deco-stop finding, which the
/// rapid-ascent fixture never produces: a sweep that really recomputes
/// replaces it, one that serves it back leaves it.
SafetyReview _staleReview(
  String diveId, {
  required int engineVersion,
  String? inputsHash,
}) {
  final at = DateTime.utc(2026, 8, 1);
  return SafetyReview(
    diveId: diveId,
    engineVersion: engineVersion,
    reviewedAt: at,
    inputsHash: inputsHash ?? _defaultFingerprint(),
    findings: [
      SafetyFinding(
        id: 'stale-$diveId',
        diveId: diveId,
        ruleId: SafetyRuleId.missedDecoStop,
        severity: SafetySeverity.values.first,
        engineVersion: engineVersion,
        createdAt: at,
      ),
    ],
  );
}

/// The fingerprint of the settings [MockSettingsNotifier] starts with.
String _defaultFingerprint() {
  final container = ProviderContainer(
    overrides: [settingsProvider.overrideWith((ref) => MockSettingsNotifier())],
  );
  try {
    return container.read(diverAnalysisSettingsProvider).fingerprint;
  } finally {
    container.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.utc(2026, 8, 8);
  late AppDatabase db;

  /// Inserts the owning diver. Required: the test database enforces foreign
  /// keys, so a dive referencing a missing diver fails with SQLITE_CONSTRAINT.
  Future<void> insertDiver(String id) async {
    final ts = now.millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: Value(id),
            name: Value('Diver $id'),
            createdAt: Value(ts),
            updatedAt: Value(ts),
          ),
        );
  }

  /// Inserts a dive owned by [diverId].
  Future<void> insertDive(String id, String diverId) async {
    final ts = now.millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diverId: Value(diverId),
            diveDateTime: Value(ts),
            createdAt: Value(ts),
            updatedAt: Value(ts),
          ),
        );
  }

  setUp(() async {
    db = await setUpTestDatabase();
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    await insertDive('d1', 'diver-a');
    await insertDive('d2', 'diver-b');
  });

  tearDown(() => tearDownTestDatabase());

  /// A container whose analysis always yields a rapid-ascent fixture, so every
  /// dive produces a persistable review.
  ///
  /// [onAnalyzeD1] runs at the start of the analysis of d1, so a test can hold
  /// it mid-load.
  ProviderContainer makeContainer(
    SafetyFindingsRepository repo, {
    Future<void> Function()? onAnalyzeD1,
  }) {
    final profile = rapidAscentProfile();
    // Stamped with the loaded settings' fingerprint, as the real pipeline
    // does: a review is saved only from an analysis that records them.
    final analysis = analyzeFixture(
      depths: profile.depths,
      timestamps: profile.timestamps,
    ).copyWith(inputsFingerprint: _defaultFingerprint());
    final container = ProviderContainer(
      overrides: [
        // Loaded settings: a review is persisted only once the diver's
        // settings have loaded.
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisProvider('d1').overrideWith((ref) async {
          await onAnalyzeD1?.call();
          return analysis;
        }),
        profileAnalysisProvider('d2').overrideWith((ref) async => analysis),
        profileAnalysisProvider(
          'd-newer',
        ).overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('sweeps every diver when diverId is null', () async {
    final repo = _RecordingRepo();
    final result = await makeContainer(
      repo,
    ).read(safetyReviewSweepProvider).run();

    expect(repo.saved, containsAll(<String>['d1', 'd2']));
    expect(result.swept, 2);
    expect(result.failed, 0);
    expect(result.cancelled, isFalse);
  });

  // Issue #3807: nothing but the sweep reads these reviews, and invalidating an
  // unlistened provider mid-load strands its future.
  for (final recompute in [false, true]) {
    test('a review invalidated mid-load does not stall the sweep '
        '(recompute: $recompute)', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final container = makeContainer(
        _RecordingRepo(),
        onAnalyzeD1: () {
          if (!started.isCompleted) started.complete();
          return gate.future;
        },
      );

      final sweep = container
          .read(safetyReviewSweepProvider)
          .run(diverId: 'diver-a', recompute: recompute);
      await started.future.timeout(const Duration(seconds: 5));
      container.invalidate(profileAnalysisProvider('d1'));
      container.invalidate(
        recompute
            ? safetyReviewRecomputeProvider('d1')
            : safetyReviewProvider('d1'),
      );
      await pumpEventQueue();
      gate.complete();

      final result = await sweep.timeout(const Duration(seconds: 5));
      expect(result.swept, 1);
    });
  }

  test('scopes to a single diver when diverId is supplied', () async {
    final repo = _RecordingRepo();
    final result = await makeContainer(
      repo,
    ).read(safetyReviewSweepProvider).run(diverId: 'diver-a');

    expect(repo.saved, <String>['d1']);
    expect(result.swept, 1);
  });

  test('sweeps oldest first so residual analysis is already cached', () async {
    final newer = now.add(const Duration(days: 1)).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d-newer'),
            diverId: const Value('diver-a'),
            diveDateTime: Value(newer),
            createdAt: Value(newer),
            updatedAt: Value(newer),
          ),
        );
    final repo = _RecordingRepo();

    await makeContainer(
      repo,
    ).read(safetyReviewSweepProvider).run(diverId: 'diver-a');

    expect(
      repo.saved,
      <String>['d1', 'd-newer'],
      reason:
          'newer profile analysis recursively awaits older dives, so the '
          'sweep must warm that cache in chronological order',
    );
  });

  test('reports progress ending at the total', () async {
    final repo = _RecordingRepo();
    final seen = <(int, int)>[];
    await makeContainer(repo)
        .read(safetyReviewSweepProvider)
        .run(onProgress: (done, total) => seen.add((done, total)));

    expect(seen.first, (0, 2), reason: 'an initial 0-of-N sizes the bar');
    expect(seen.last, (2, 2));
  });

  test('stops early and reports cancelled when isCancelled fires', () async {
    final repo = _RecordingRepo();
    final result = await makeContainer(
      repo,
    ).read(safetyReviewSweepProvider).run(isCancelled: () => true);

    expect(repo.saved, isEmpty);
    expect(result.cancelled, isTrue);
    expect(result.swept, 0);
  });

  // Issue #6050: a dive can take minutes to analyse, or never settle, and the
  // restore barrier's Skip button and leaving the settings page both cancel
  // through isCancelled.
  for (final recompute in [false, true]) {
    test('cancelling does not wait for the dive being analysed '
        '(recompute: $recompute)', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final repo = _RecordingRepo();
      final container = makeContainer(
        repo,
        onAnalyzeD1: () {
          if (!started.isCompleted) started.complete();
          return gate.future;
        },
      );
      var cancelled = false;

      final sweep = container
          .read(safetyReviewSweepProvider)
          .run(recompute: recompute, isCancelled: () => cancelled);
      await started.future;
      cancelled = true;

      final result = await sweep.timeout(const Duration(seconds: 5));
      expect(result.cancelled, isTrue);
      expect(result.swept, 0, reason: 'd1 never finished');
      expect(result.failed, 0);

      // The dive left behind settles without anyone waiting for it. A review
      // that was only being filled in is still saved; one of "Analyze all
      // dives" is dropped with the sweep that asked for it.
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();
      expect(repo.saved, recompute ? isEmpty : ['d1']);
    });
  }

  test('an empty logbook sweeps nothing and reports a zero total', () async {
    await db.delete(db.dives).go();
    final repo = _RecordingRepo();
    final seen = <(int, int)>[];

    final result = await makeContainer(repo)
        .read(safetyReviewSweepProvider)
        .run(onProgress: (done, total) => seen.add((done, total)));

    expect(result.swept, 0);
    expect(result.failed, 0);
    expect(result.cancelled, isFalse);
    expect(seen, <(int, int)>[(0, 0)]);
  });

  test('does nothing when the master toggle is off', () async {
    final repo = _RecordingRepo();
    final container = ProviderContainer(
      overrides: [
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(safetyReviewSweepProvider).run();

    expect(repo.saved, isEmpty);
    expect(result.swept, 0);
    expect(result.cancelled, isFalse);
  });

  test('counts a failing dive and still sweeps the rest', () async {
    final repo = _RecordingRepo();
    final profile = rapidAscentProfile();
    // Stamped with the loaded settings' fingerprint, as the real pipeline
    // does: a review is saved only from an analysis that records them.
    final analysis = analyzeFixture(
      depths: profile.depths,
      timestamps: profile.timestamps,
    ).copyWith(inputsFingerprint: _defaultFingerprint());
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisProvider(
          'd1',
        ).overrideWith((ref) async => throw StateError('corrupt profile')),
        profileAnalysisProvider('d2').overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(safetyReviewSweepProvider).run();

    expect(result.failed, 1);
    expect(
      result.swept,
      2,
      reason: 'swept counts dives visited, not successes',
    );
    expect(repo.saved, <String>['d2']);
  });
  group('recompute (issue #1643)', () {
    Set<SafetyRuleId> rulesOf(_StoringRepo repo, String diveId) => {
      for (final f in repo.stored[diveId]!.findings) f.ruleId,
    };

    test('recomputes a review that is already current', () async {
      final repo = _StoringRepo();
      repo.stored['d1'] = _staleReview(
        'd1',
        engineVersion: SafetyReviewService.engineVersion,
      );

      final result = await makeContainer(
        repo,
      ).read(safetyReviewSweepProvider).run(recompute: true);

      expect(result.swept, 2);
      // d2 had no review, so it shows what grading this profile yields.
      expect(rulesOf(repo, 'd2'), contains(SafetyRuleId.rapidAscent));
      expect(
        rulesOf(repo, 'd1'),
        rulesOf(repo, 'd2'),
        reason:
            'Analyze all dives must grade the profile again, not serve '
            'back a stored review whose findings came from older data',
      );
    });

    test('without recompute a current review is served as stored', () async {
      final repo = _StoringRepo();
      // d2 is another diver's dive with the same start, so the gas sharing
      // rule reads it and its revision is part of d1's inputs (#5709).
      final companions = await GasSharingInputsRepository(
        db: db,
      ).findCompanions('d1');
      expect(companions.companions.map((c) => c.diveId), ['d2']);
      repo.stored['d1'] = _staleReview(
        'd1',
        engineVersion: SafetyReviewService.engineVersion,
        inputsHash: safetyReviewInputsHash(
          _defaultFingerprint(),
          0,
          companionRevision: companions.revision,
        ),
      );

      await makeContainer(repo).read(safetyReviewSweepProvider).run();

      expect(
        rulesOf(repo, 'd1'),
        {SafetyRuleId.missedDecoStop},
        reason:
            'the post-restore sweep only fills gaps; restored reviews '
            'are already current',
      );
    });

    test('keeps a review written by a newer engine', () async {
      final repo = _StoringRepo();
      repo.stored['d1'] = _staleReview(
        'd1',
        engineVersion: SafetyReviewService.engineVersion + 1,
      );

      await makeContainer(
        repo,
      ).read(safetyReviewSweepProvider).run(recompute: true);

      expect(rulesOf(repo, 'd1'), {
        SafetyRuleId.missedDecoStop,
      }, reason: 'an older engine must not overwrite a newer peer\'s review');
    });
  });
}
