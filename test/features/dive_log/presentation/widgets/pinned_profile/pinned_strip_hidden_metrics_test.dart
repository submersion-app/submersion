import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_strip_hidden_metrics.dart';

/// The strip hides the same active lines the full chart does (#5299).
void main() {
  const diveId = 'dive-1';

  ProfileAnalysis recording(Set<ComputerMetric> metrics) =>
      ProfileAnalysis.empty().copyWith(recordedComputerMetrics: metrics);

  Future<Set<ComputerMetric>> hiddenFor(
    WidgetTester tester, {
    required ProfileAnalysis? active,
    ProfileAnalysis? overlay,
    MetricDataSource tts = MetricDataSource.computer,
  }) async {
    late Set<ComputerMetric> hidden;
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceProfileAnalysisProvider.overrideWith(
            (ref, key) async => overlay,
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
      widgetRef.read(overlaySourcesProvider(diveId).notifier).state = {'b'};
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
}
