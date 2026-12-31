import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/gas_sharing_inputs_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/analysis_settings_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/deferred_settings_notifier.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../domain/services/safety_review_fixtures.dart';

/// In-memory [SafetyFindingsRepository] with no database.
class _FakeRepo extends SafetyFindingsRepository {
  _FakeRepo({this.stored});

  SafetyReview? stored;
  SafetyReview? saved;
  int saves = 0;

  @override
  Future<SafetyReview?> getReview(String diveId) async => stored;

  @override
  Future<SafetyReview> saveReview(SafetyReview review) async {
    saves++;
    return saved = review;
  }
}

/// Gas sharing inputs for dive d1 with the companions [buddies]. A dive
/// reads as unreadable when [allUnreadable] is set or it is in
/// [unreadableIds], as its entry in [series] otherwise, and as not
/// judgeable when it has none.
class _CompanionInputs extends Fake implements GasSharingInputsRepository {
  _CompanionInputs({
    this.allUnreadable = false,
    this.buddies = const ['buddy'],
    this.unreadableIds = const {},
    this.series = const {},
  });

  final bool allUnreadable;
  final List<String> buddies;
  final Set<String> unreadableIds;
  final Map<String, GasSharingSeries> series;

  @override
  Future<GasSharingCompanions> findCompanions(String diveId) async =>
      GasSharingCompanions(
        companions: [
          for (final b in buddies)
            GasSharingCompanion(diveId: b, startOffsetSeconds: 0),
        ],
        revision: '${[for (final b in buddies) '$b@1'].join(',')}/1',
      );

  @override
  Future<GasSharingSeries?> loadSeries(String diveId) async {
    if (allUnreadable || unreadableIds.contains(diveId)) {
      throw GasSharingInputsUnreadable(diveId);
    }
    return series[diveId];
  }
}

/// A square dive at 20 m whose cylinder drops 3 bar a minute, and
/// [inPeriod] bar a minute from 1200 to 1680 s.
GasSharingSeries _sharingSeries({required double inPeriod}) {
  final pressures = <GasSharingSample>[];
  var bar = 200.0;
  for (var t = 0; t <= 3000; t += 10) {
    pressures.add((t: t, value: bar));
    bar -= (t >= 1200 && t < 1680 ? inPeriod : 3) * 10 / 60;
  }
  return GasSharingSeries(
    depths: [for (var t = 0; t <= 3000; t += 10) (t: t, value: 20.0)],
    pressures: pressures,
  );
}

/// A settings notifier whose latest load failed: [state] is not the active
/// diver's settings (the placeholder, or the previous diver's after a switch).
class _FailedLoadSettingsNotifier extends MockSettingsNotifier {
  @override
  Future<void> get settingsLoaded async =>
      throw StateError('settings read failed');
}

void main() {
  final now = DateTime.utc(2026, 7, 16);

  // A real in-memory DB backs every test: the provider self-invalidates on the
  // dive repository's detail-change stream, which resolves diveRepositoryProvider
  // -> DiveRepository -> DatabaseService.instance. Without a wired database that
  // watch would throw on build.
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    final ts = now.millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(ts),
            createdAt: Value(ts),
            updatedAt: Value(ts),
          ),
        );
  });

  tearDown(() => tearDownTestDatabase());

  SafetyReview storedReview(int version, {String? inputsHash}) => SafetyReview(
    diveId: 'd1',
    engineVersion: version,
    reviewedAt: now,
    inputsHash: inputsHash,
    findings: const [],
  );

  /// The fingerprint of the settings [MockSettingsNotifier] starts with.
  String defaultFingerprint() {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);
    return container.read(diverAnalysisSettingsProvider).fingerprint;
  }

  test(
    'returns the stored review when its engine and inputs are current',
    () async {
      final repo = _FakeRepo(
        stored: storedReview(
          SafetyReviewService.engineVersion,
          inputsHash: defaultFingerprint(),
        ),
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(result, isNotNull);
      expect(repo.saved, isNull, reason: 'a current review is not recomputed');
    },
  );

  test(
    'returns stored without computing when the master toggle is off',
    () async {
      final repo = _FakeRepo();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(result, isNull);
      expect(repo.saved, isNull);
    },
  );

  // Issue #2564: after a diver switch the settings notifier still holds the
  // previous diver's settings until the new diver's row loads. A dive opened
  // in that window must not be reviewed, and the review saved, because the
  // PREVIOUS diver had the review on.
  test("does not compute a review on the previous diver's toggle while a "
      "diver switch loads the new diver's settings", () async {
    final repo = _FakeRepo();
    final profile = rapidAscentProfile();
    final analysis = analyzeFixture(
      depths: profile.depths,
      timestamps: profile.timestamps,
    );
    final settings = DeferredSettingsNotifier(
      initial: const AppSettings(safetyReviewEnabled: true),
      switching: true,
    );
    final container = ProviderContainer(
      overrides: [
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        settingsProvider.overrideWith((ref) => settings),
        profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);

    final review = container.read(safetyReviewProvider('d1').future);
    await pumpEventQueue();
    settings.finishLoad(const AppSettings(safetyReviewEnabled: false));

    expect(await review, isNull);
    expect(
      repo.saved,
      isNull,
      reason: 'the new diver has the safety review switched off',
    );
  });

  test('returns stored when the profile analysis is unavailable', () async {
    final repo = _FakeRepo();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisProvider('d1').overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(safetyReviewProvider('d1').future);
    expect(result, isNull);
    expect(repo.saved, isNull);
  });

  test(
    'computes, saves, and returns a fresh review when none is stored',
    () async {
      final repo = _FakeRepo();
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(result, isNotNull);
      expect(result!.engineVersion, SafetyReviewService.engineVersion);
      expect(result.findings, isNotEmpty);
      expect(repo.saved, isNotNull, reason: 'a computed review is persisted');
    },
  );

  group('an earlier dive that changed after the review (#3924)', () {
    Future<void> insertEarlier({required int updatedAt}) => db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('earlier'),
            diveDateTime: Value(
              now.subtract(const Duration(hours: 6)).millisecondsSinceEpoch,
            ),
            createdAt: Value(now.millisecondsSinceEpoch),
            updatedAt: Value(updatedAt),
          ),
        );

    Future<void> rewriteEarlier({required int updatedAt}) => db.customStatement(
      "UPDATE dives SET updated_at = $updatedAt WHERE id = 'earlier'",
    );

    Future<String> currentHash() async => safetyReviewInputsHash(
      defaultFingerprint(),
      await DiveRepository().getResidualHistoryRevision('d1'),
    );

    ProviderContainer containerFor(_FakeRepo repo) {
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    _FakeRepo repoWith(String inputsHash) => _FakeRepo(
      stored: storedReview(
        SafetyReviewService.engineVersion,
        inputsHash: inputsHash,
      ),
    );

    test('keeps a review of the same history', () async {
      await insertEarlier(updatedAt: 1000);
      final repo = repoWith(await currentHash());

      await containerFor(repo).read(safetyReviewProvider('d1').future);

      expect(repo.saves, 0);
    });

    test('reviews the dive again after a later write', () async {
      await insertEarlier(updatedAt: 1000);
      final repo = repoWith(await currentHash());
      await rewriteEarlier(updatedAt: 2000);

      await containerFor(repo).read(safetyReviewProvider('d1').future);

      expect(repo.saves, 1);
    });

    test('reviews the dive again after a write stamped earlier', () async {
      // A peer's clock ran ahead, then a local edit stamped an earlier time.
      await insertEarlier(updatedAt: 2000);
      final repo = repoWith(await currentHash());
      await rewriteEarlier(updatedAt: 1000);

      await containerFor(repo).read(safetyReviewProvider('d1').future);

      expect(repo.saves, 1);
    });

    test('reviews a plan again once it is logged', () async {
      await db.customStatement(
        "UPDATE dives SET is_planned = 1 WHERE id = 'd1'",
      );
      final repo = repoWith(await currentHash());
      await db.customStatement(
        "UPDATE dives SET is_planned = 0 WHERE id = 'd1'",
      );

      await containerFor(repo).read(safetyReviewProvider('d1').future);

      expect(repo.saves, 1);
    });

    test('settles once saved, so a save cannot recompute forever', () async {
      await insertEarlier(updatedAt: 1000);
      final repo = repoWith('stale');
      final container = containerFor(repo);

      await container.read(safetyReviewProvider('d1').future);
      repo.stored = repo.saved;
      container.invalidate(safetyReviewProvider('d1'));
      await container.read(safetyReviewProvider('d1').future);

      expect(repo.saves, 1);
      expect(repo.saved!.inputsHash, await currentHash());
    });

    test('never touches a review from a newer build', () async {
      await insertEarlier(updatedAt: 1000);
      final repo = _FakeRepo(
        stored: storedReview(SafetyReviewService.engineVersion + 1),
      );

      await containerFor(repo).read(safetyReviewProvider('d1').future);

      expect(repo.saves, 0);
    });
  });

  // Issue #2592: a review records the settings its analysis ran on, and a
  // change to them invalidates it. A review stored from another diver's
  // settings (#2564), from settings since edited, or before inputs were
  // recorded at all is recomputed rather than served for good.
  for (final (label, storedHash) in [
    ('different settings', 'a1;gf=30/70;some-other-diver'),
    ('no recorded inputs (stored by an older build)', null),
  ]) {
    test('recomputes a current-engine review stored with $label', () async {
      final repo = _FakeRepo(
        stored: storedReview(
          SafetyReviewService.engineVersion,
          inputsHash: storedHash,
        ),
      );
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(repo.saved, isNotNull, reason: 'a stale review is recomputed');
      expect(
        repo.saved!.inputsHash,
        defaultFingerprint(),
        reason: 'the recomputed review records the inputs it came from',
      );
      expect(result!.findings, isNotEmpty);
    });
  }

  // A source switched on the chart changes the analysis, not the diver's
  // settings. Saving that analysis would rewrite and re-sync the review on
  // every toggle, and tombstone a dismissed finding that stopped firing under
  // the toggled source, so it comes back undismissed on the way back.
  test('does not save a review from an analysis run on other inputs', () async {
    final stored = storedReview(
      SafetyReviewService.engineVersion,
      inputsHash: 'a1;settings-since-changed',
    );
    final repo = _FakeRepo(stored: stored);
    final profile = rapidAscentProfile();
    final analysis = analyzeFixture(
      depths: profile.depths,
      timestamps: profile.timestamps,
    ).copyWith(inputsFingerprint: 'a1;a-chart-source-toggle');
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(safetyReviewProvider('d1').future);
    expect(repo.saved, isNull);
    expect(result, stored, reason: 'the stored review is shown instead');
  });

  // Issue #5709 review: getDiveProfile reads a failure as an empty profile.
  // Saving the review without the rule's findings would drop them under
  // inputs that read as current, and returning the stored review instead
  // would let one buddy's broken recording stop this dive's review for good.
  // So the stored periods are carried into a review that is saved.
  group('a gas sharing input', () {
    Future<_FakeRepo> review({
      required _CompanionInputs inputs,
      SafetyReview? Function(ProfileAnalysis analysis)? stored,
    }) async {
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      final repo = _FakeRepo(stored: stored?.call(analysis));
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
          gasSharingInputsRepositoryProvider.overrideWithValue(inputs),
        ],
      );
      addTearDown(container.dispose);
      await container.read(safetyReviewProvider('d1').future);
      return repo;
    }

    List<SafetyFinding> gasSharingOf(SafetyReview review) => [
      for (final f in review.findings)
        if (f.ruleId == SafetyRuleId.gasSharing) f,
    ];

    test('that cannot be read keeps the stored periods, ids and all', () async {
      late SafetyFinding kept;
      final repo = await review(
        inputs: _CompanionInputs(allUnreadable: true),
        stored: (analysis) {
          // The engine's own finding, so its id is the deterministic one a
          // saved review must reproduce for its dismissal to carry over.
          kept = gasSharingOf(
            SafetyReview(
              diveId: 'd1',
              engineVersion: SafetyReviewService.engineVersion,
              reviewedAt: now,
              findings: const SafetyReviewService().review(
                diveId: 'd1',
                analysis: analysis,
                now: now,
                gasSharing: const [
                  GasSharingPeriod(
                    startTimestamp: 600,
                    endTimestamp: 840,
                    rateRatio: 0.05,
                  ),
                ],
              ),
            ),
          ).single.copyWith(dismissedAt: now);
          return SafetyReview(
            diveId: 'd1',
            engineVersion: SafetyReviewService.engineVersion - 1,
            reviewedAt: now,
            inputsHash: defaultFingerprint(),
            findings: [kept],
          );
        },
      );

      expect(repo.saved, isNotNull, reason: 'the rest of the review is graded');
      final carried = gasSharingOf(repo.saved!).single;
      expect(carried.id, kept.id);
      expect(carried.startTimestamp, 600);
      expect(carried.endTimestamp, 840);
      expect(carried.value, 0.05);
      expect(
        repo.saved!.inputsHash,
        endsWith(';buddy=buddy@1/1;partial'),
        reason: 'a partial result never reads as current, so it is retried',
      );
    });

    test('that cannot be read on a dive never reviewed still saves a '
        'review', () async {
      final repo = await review(inputs: _CompanionInputs(allUnreadable: true));

      expect(repo.saved, isNotNull);
      expect(gasSharingOf(repo.saved!), isEmpty);
    });

    // Review of #5711: one buddy's broken recording must not hide a share
    // with another.
    _CompanionInputs teamWithABrokenRecording() => _CompanionInputs(
      buddies: const ['broken', 'buddy'],
      unreadableIds: const {'broken'},
      series: {
        'd1': _sharingSeries(inPeriod: 0),
        'buddy': _sharingSeries(inPeriod: 6),
      },
    );

    test(
      'that cannot be read does not stop the next buddy being read',
      () async {
        final repo = await review(inputs: teamWithABrokenRecording());

        expect(repo.saved, isNotNull);
        final found = gasSharingOf(repo.saved!);
        expect(found, hasLength(1));
        expect(found.single.value, lessThan(0.75), reason: 'd1 received');
        expect(repo.saved!.inputsHash, endsWith(';partial'));
      },
    );

    test('a partial result read again unchanged is not saved again', () async {
      final first = await review(inputs: teamWithABrokenRecording());

      final again = await review(
        inputs: teamWithABrokenRecording(),
        stored: (_) => first.saved,
      );

      expect(
        again.saves,
        0,
        reason:
            'a save ticks the stream the review rebuilds on, so saving the '
            'same partial result again would loop',
      );
    });

    // Review of #5711: a review synced from a peer can differ in the last
    // bit of a value computed with math.exp or math.pow. Compared by value,
    // it would never match and the two devices would rewrite it in turn.
    test('a partial review from a peer with a value off in the last bit is '
        'not saved again', () async {
      final first = await review(inputs: teamWithABrokenRecording());
      final saved = first.saved!;
      final fromPeer = SafetyReview(
        diveId: saved.diveId,
        engineVersion: saved.engineVersion,
        reviewedAt: saved.reviewedAt,
        inputsHash: saved.inputsHash,
        findings: [
          for (final f in saved.findings)
            f.copyWith(value: f.value == null ? null : f.value! + 1e-12),
        ],
      );

      final again = await review(
        inputs: teamWithABrokenRecording(),
        stored: (_) => fromPeer,
      );

      expect(again.saves, 0);
    });

    test('that cannot be judged is passed over and the review saved', () async {
      final repo = await review(
        inputs: _CompanionInputs(),
        stored: (_) => storedReview(
          SafetyReviewService.engineVersion - 1,
          inputsHash: defaultFingerprint(),
        ),
      );

      expect(
        repo.saved,
        isNotNull,
        reason:
            'a dive with no series is simply not judged, and the rest of the '
            'review is saved',
      );
      expect(repo.saved!.inputsHash, endsWith(';buddy=buddy@1/1'));
    });
  });

  // Copilot review on #2748: when the active diver's settings fail to load,
  // state still holds the placeholder or, after a switch, the previous
  // diver's settings. Nothing may be persisted from an analysis built on it.
  test(
    'does not save a review when the diver settings failed to load',
    () async {
      final repo = _FakeRepo();
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => _FailedLoadSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(repo.saved, isNull);
      expect(result, isNull, reason: 'only what is stored is shown');
    },
  );

  // Copilot review on #2748: a review this build cannot judge is kept. One
  // from a newer engine, or carrying a fingerprint format newer than this
  // build writes, came from a newer peer; recomputing it here would overwrite
  // it, and the peer would recompute it back on every sync.
  for (final (label, version, hash) in [
    ('a newer engine', SafetyReviewService.engineVersion + 1, 'a9;gf=1/1'),
    (
      'a newer fingerprint format',
      SafetyReviewService.engineVersion,
      'a9;gf=1/1',
    ),
  ]) {
    test('keeps a review stored by $label', () async {
      final stored = storedReview(version, inputsHash: hash);
      final repo = _FakeRepo(stored: stored);
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(safetyReviewProvider('d1').future);
      expect(repo.saved, isNull);
      expect(result, stored);
    });
  }

  test('does not save from an analysis that records no inputs', () async {
    final repo = _FakeRepo();
    final profile = rapidAscentProfile();
    final analysis = analyzeFixture(
      depths: profile.depths,
      timestamps: profile.timestamps,
    );
    expect(analysis.inputsFingerprint, isNull);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        safetyFindingsRepositoryProvider.overrideWithValue(repo),
        safetyReviewEnabledProvider.overrideWithValue(true),
        profileAnalysisProvider('d1').overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);

    await container.read(safetyReviewProvider('d1').future);
    expect(repo.saved, isNull);
  });

  // Regression: a freshly synced library imports safety review/finding rows
  // straight into their tables (SyncDataSerializer.insertOnConflictUpdate),
  // bypassing every local notifier. The one-shot safetyReviewProvider must
  // still pick them up without an app restart -- it did not before the
  // self-invalidation hook on the dive detail-change stream (which now
  // includes the safety tables) was added.
  test(
    'a synced safety review row refreshes the provider without a restart',
    () async {
      // A real repository over the in-memory DB, not the fake: the point is
      // that a raw table write becomes visible through the provider.
      final repo = SafetyFindingsRepository(db: db);
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          // No profile: the compute path returns null, so the first read
          // caches null exactly like opening a dive mid-sync.
          profileAnalysisProvider('d1').overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);

      // Keep the provider alive like an on-screen detail widget so an
      // invalidation actually rebuilds it.
      final sub = container.listen(safetyReviewProvider('d1'), (_, _) {});
      addTearDown(sub.close);

      expect(
        await container.read(safetyReviewProvider('d1').future),
        isNull,
        reason: 'nothing analyzed and no profile yet',
      );

      // Simulate the sync import writing the review + one finding directly.
      final ts = now.millisecondsSinceEpoch;
      await db
          .into(db.diveSafetyReviews)
          .insertOnConflictUpdate(
            DiveSafetyReviewsCompanion.insert(
              diveId: 'd1',
              engineVersion: SafetyReviewService.engineVersion,
              reviewedAt: ts,
            ),
          );
      await db
          .into(db.diveSafetyFindings)
          .insert(
            DiveSafetyFindingsCompanion.insert(
              id: 'f1',
              diveId: 'd1',
              ruleId: SafetyRuleId.sawtoothProfile.dbValue,
              severity: SafetySeverity.caution.dbValue,
              engineVersion: SafetyReviewService.engineVersion,
              createdAt: ts,
              value: const Value(3),
              startTimestamp: const Value(578),
              endTimestamp: const Value(2582),
            ),
          );

      // Wait past the change-tick debounce so invalidateSelfWhen fires.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();

      final refreshed = await container.read(safetyReviewProvider('d1').future);
      expect(
        refreshed,
        isNotNull,
        reason: 'the synced review must be visible without an app restart',
      );
      expect(refreshed!.findings, hasLength(1));
      expect(refreshed.findings.single.ruleId, SafetyRuleId.sawtoothProfile);
    },
  );

  // PR #3445 review: invalidation does not cancel a build already past its
  // awaits, so a superseded build could still save and overwrite the review
  // its replacement (or the Analyze all dives recompute) just wrote.
  group('a superseded build', () {
    late _FakeRepo repo;
    late Completer<void> gate;
    late ProviderContainer container;

    /// A container whose analysis waits on [gate], so a build can be
    /// invalidated while it is parked there.
    setUp(() {
      repo = _FakeRepo();
      gate = Completer<void>();
      final profile = rapidAscentProfile();
      final analysis = analyzeFixture(
        depths: profile.depths,
        timestamps: profile.timestamps,
      ).copyWith(inputsFingerprint: defaultFingerprint());
      container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          safetyFindingsRepositoryProvider.overrideWithValue(repo),
          safetyReviewEnabledProvider.overrideWithValue(true),
          profileAnalysisProvider('d1').overrideWith((ref) async {
            await gate.future;
            return analysis;
          }),
        ],
      );
      addTearDown(container.dispose);
    });

    test('does not save when its replacement does', () async {
      final sub = container.listen(safetyReviewProvider('d1'), (_, _) {});
      addTearDown(sub.close);

      // The first build is now parked on the analysis.
      await pumpEventQueue();
      container.invalidate(safetyReviewProvider('d1'));
      final replacement = container.read(safetyReviewProvider('d1').future);
      gate.complete();
      await replacement;
      await pumpEventQueue();

      expect(
        repo.saves,
        1,
        reason: 'only the build that replaced the invalidated one may save',
      );
    });

    test('does not save with nothing rebuilding it', () async {
      // The sweep's case: the replacement build only starts once the
      // recompute has written, so ref.mounted alone would still be true.
      unawaited(container.read(safetyReviewProvider('d1').future));
      await pumpEventQueue();
      container.invalidate(safetyReviewProvider('d1'));
      gate.complete();
      await pumpEventQueue();

      expect(repo.saves, 0, reason: 'the invalidated build stands down');
    });
  });
}
