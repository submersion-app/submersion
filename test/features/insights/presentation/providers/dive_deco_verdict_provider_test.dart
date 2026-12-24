import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/presentation/providers/analysis_settings_provider.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/presentation/providers/dive_deco_verdict_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../dive_log/domain/services/safety_review_fixtures.dart';

/// Answers the recorded-signal scan with [scan], or throws.
class _FakeInsightsRepository implements InsightsRepository {
  _FakeInsightsRepository(this.scan);

  final DecoSignalScan? scan;

  /// When set, the scan waits for it before it answers.
  Future<void>? hold;
  Set<String>? askedFor;
  bool? statsScoped;

  @override
  Future<DecoSignalScan> scanRecordedDecoSignals({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    bool statsScoped = true,
    Set<String>? onlyDiveIds,
  }) async {
    askedFor = onlyDiveIds;
    this.statsScoped = statsScoped;
    await hold;
    final answer = scan;
    if (answer == null) throw StateError('scan failed');
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DecoSignalScan _scan({
  Set<String> deco = const {},
  Set<String> noDeco = const {},
  Map<String, int> compute = const {},
  Set<String> noProfile = const {},
}) => (
  recordedDeco: deco,
  recordedNoDeco: noDeco,
  needsCompute: compute,
  noProfile: noProfile,
);

/// The verdict a chart preset's deco rule reads (issue #5504) is the one
/// Insights gives for the same dive.
void main() {
  const diveId = 'd1';
  late LocalCacheDatabase cacheDb;

  setUp(() {
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    LocalCacheDatabaseService.instance.setTestDatabase(cacheDb);
  });

  tearDown(() async {
    await cacheDb.close();
    LocalCacheDatabaseService.instance.resetForTesting();
  });

  ({
    ProviderContainer container,
    _FakeInsightsRepository repo,
    int Function() analyses,
  })
  build(
    DecoSignalScan? scan, {
    List<int>? ndlCurve,
    String Function(Ref ref)? ranOn,
  }) {
    final repo = _FakeInsightsRepository(scan);
    var analyses = 0;
    final profile = rapidAscentProfile();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(const AppSettings()),
        ),
        insightsRepositoryProvider.overrideWithValue(repo),
        profileAnalysisProvider(diveId).overrideWith((ref) async {
          analyses++;
          return analyzeFixture(
            depths: profile.depths,
            timestamps: profile.timestamps,
          ).copyWith(
            ndlCurve: ndlCurve ?? const [60],
            inputsFingerprint:
                ranOn?.call(ref) ??
                ref.read(diverAnalysisSettingsProvider).fingerprint,
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    return (container: container, repo: repo, analyses: () => analyses);
  }

  test('a dive whose computer recorded deco is a deco dive', () async {
    final t = build(_scan(deco: {diveId}));

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isTrue,
    );
    expect(t.analyses(), 0, reason: 'the recorded signal answers alone');
  });

  test('a dive whose computer recorded no deco is a no-deco dive', () async {
    final t = build(_scan(noDeco: {diveId}));

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isFalse,
    );
    expect(t.analyses(), 0);
  });

  test('a dive with no profile has no verdict', () async {
    final t = build(_scan(noProfile: {diveId}));

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isNull,
    );
  });

  test('a dive the scan does not answer for has no verdict', () async {
    final t = build(_scan());

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isNull,
    );
  });

  test('the scan is asked about this dive alone, whatever its stats '
      'exclusion', () async {
    final t = build(_scan(noProfile: {diveId}));

    await t.container.read(diveDecoVerdictProvider(diveId).future);

    expect(t.repo.askedFor, {diveId});
    expect(t.repo.statsScoped, isFalse);
  });

  test('a dive with no recorded signal takes the analysis: deco', () async {
    final t = build(_scan(compute: {diveId: 7}), ndlCurve: const [20, -1]);

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isTrue,
    );
    expect(t.analyses(), 1);
  });

  test('a dive with no recorded signal takes the analysis: no deco', () async {
    final t = build(_scan(compute: {diveId: 7}), ndlCurve: const [20, 5]);

    expect(
      await t.container.read(diveDecoVerdictProvider(diveId).future),
      isFalse,
    );
  });

  test(
    'a source switched on the chart does not cost a dive its verdict',
    () async {
      // The analysis on screen runs on the chart's own sources, which carry
      // over from dive to dive. The classification keeps no answer from it,
      // but the dive's deco obligation does not depend on a source.
      final t = build(
        _scan(compute: {diveId: 7}),
        ndlCurve: const [20, -1],
        ranOn: (ref) => ref.read(analysisSettingsProvider).fingerprint,
      );
      addTearDown(t.container.listen(profileLegendProvider, (_, _) {}).close);
      t.container
          .read(profileLegendProvider.notifier)
          .setNdlSource(MetricDataSource.calculated);
      expect(
        t.container.read(analysisSettingsProvider).fingerprint,
        isNot(t.container.read(diverAnalysisSettingsProvider).fingerprint),
      );

      expect(
        await t.container.read(diveDecoVerdictProvider(diveId).future),
        isTrue,
      );
    },
  );

  test(
    'an analysis run on other inputs than the chart\'s gives no verdict',
    () async {
      final t = build(
        _scan(compute: {diveId: 7}),
        ndlCurve: const [20, -1],
        ranOn: (_) => 'some other settings',
      );

      expect(
        await t.container.read(diveDecoVerdictProvider(diveId).future),
        isNull,
      );
    },
  );

  test(
    'the verdict is finished once begun, with nobody left listening',
    () async {
      // The chart state stops listening the moment another dive is shown. The
      // provider must not carry on with a ref that was disposed under it.
      final t = build(_scan(compute: {diveId: 7}), ndlCurve: const [20, -1]);
      final gate = Completer<void>();
      t.repo.hold = gate.future;

      final listener = t.container.listen(
        diveDecoVerdictProvider(diveId),
        (_, _) {},
      );
      await pumpEventQueue();
      listener.close();
      await t.container.pump();
      gate.complete();
      await pumpEventQueue();

      expect(t.analyses(), 1);
    },
  );

  test('a scan that fails is an error, not a verdict', () async {
    final t = build(null);

    await expectLater(
      t.container.read(diveDecoVerdictProvider(diveId).future),
      throwsStateError,
    );
  });
}
