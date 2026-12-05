import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_strip_hidden_metrics.dart';

/// The strip hides the same active lines the full chart does (#5299).
void main() {
  const diveId = 'dive-1';

  ProfileAnalysis recording(Set<ComputerMetric> metrics) =>
      ProfileAnalysis.empty().copyWith(recordedComputerMetrics: metrics);

  final now = DateTime(2026, 6, 1, 10);
  DiveDataSource source(String id, {bool isPrimary = false}) => DiveDataSource(
    id: id,
    diveId: diveId,
    computerId: id,
    isPrimary: isPrimary,
    importedAt: now,
    createdAt: now,
  );
  SourceProfile profileOf(String id) => SourceProfile(
    sourceId: id,
    computerId: id,
    isEdited: false,
    points: const [],
  );

  Future<Set<ComputerMetric>> hiddenFor(
    WidgetTester tester, {
    required ProfileAnalysis? active,
    ProfileAnalysis? overlay,
    MetricDataSource tts = MetricDataSource.computer,
    Set<String> overlayIds = const {'b'},
    String? activeId,
  }) async {
    late Set<ComputerMetric> hidden;
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceProfileAnalysisProvider.overrideWith(
            (ref, key) async => overlay,
          ),
          // 'a' is the primary source; 'b' has a row and a profile.
          diveDataSourcesProvider.overrideWith(
            (ref, id) async => [source('a', isPrimary: true), source('b')],
          ),
          sourceProfilesProvider.overrideWith(
            (ref, id) async => {'a': profileOf('a'), 'b': profileOf('b')},
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              widgetRef = ref;
              hidden = watchHiddenComputerMetrics(ref, diveId, active);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    widgetRef.read(profileLegendProvider.notifier)
      ..setNdlSource(MetricDataSource.computer)
      ..setTtsSource(tts)
      ..setCnsSource(MetricDataSource.computer)
      ..setGtrSource(MetricDataSource.computer);
    if (overlay != null) {
      widgetRef.read(overlaySourcesProvider(diveId).notifier).state =
          overlayIds;
    }
    if (activeId != null) {
      widgetRef.read(activeDiveSourceProvider(diveId).notifier).state =
          activeId;
    }
    await tester.pumpAndSettle();
    return hidden;
  }

  testWidgets('hides nothing before the computer data was looked at', (
    tester,
  ) async {
    expect(await hiddenFor(tester, active: null), isEmpty);
    expect(await hiddenFor(tester, active: ProfileAnalysis.empty()), isEmpty);
  });

  testWidgets('hides nothing when the computer recorded every metric', (
    tester,
  ) async {
    final all = recording(ComputerMetric.values.toSet());
    expect(
      await hiddenFor(tester, active: all, overlay: recording({})),
      isEmpty,
    );
  });

  testWidgets('hides what only an overlaid computer recorded, on DC', (
    tester,
  ) async {
    final hidden = await hiddenFor(
      tester,
      active: recording({ComputerMetric.ndl}),
      overlay: recording({ComputerMetric.ndl, ComputerMetric.tts}),
    );
    expect(hidden, {ComputerMetric.tts});
  });

  testWidgets('hides nothing on Calc', (tester) async {
    final hidden = await hiddenFor(
      tester,
      active: recording({ComputerMetric.ndl}),
      overlay: recording({ComputerMetric.ndl, ComputerMetric.tts}),
      tts: MetricDataSource.calculated,
    );
    expect(hidden, isEmpty);
  });

  testWidgets('hides nothing without an overlay', (tester) async {
    expect(
      await hiddenFor(tester, active: recording({ComputerMetric.ndl})),
      isEmpty,
    );
  });

  testWidgets('counts only the overlays the chart draws', (tester) async {
    final active = recording({ComputerMetric.ndl});
    final overlay = recording({ComputerMetric.ndl, ComputerMetric.tts});

    // A stale id with no source row is skipped, as the chart host skips it.
    expect(
      await hiddenFor(
        tester,
        active: active,
        overlay: overlay,
        overlayIds: {'gone'},
      ),
      isEmpty,
    );
    // So is the active source among the overlay ids.
    expect(
      await hiddenFor(
        tester,
        active: active,
        overlay: overlay,
        overlayIds: {'b'},
        activeId: 'b',
      ),
      isEmpty,
    );
  });
}
