import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/computer_metric_visibility.dart';

void main() {
  const onDc = ProfileLegendState();
  const onCalc = ProfileLegendState(
    ndlSource: MetricDataSource.calculated,
    ttsSource: MetricDataSource.calculated,
    cnsSource: MetricDataSource.calculated,
    gtrSource: MetricDataSource.calculated,
  );

  group('hiddenComputerMetrics', () {
    test('hides on DC what this computer did not record but another did', () {
      expect(
        hiddenComputerMetrics(
          recorded: const {ComputerMetric.ndl},
          state: onDc,
          others: const [
            {ComputerMetric.ndl},
            {ComputerMetric.ndl, ComputerMetric.tts, ComputerMetric.cns},
          ],
        ),
        {ComputerMetric.tts, ComputerMetric.cns},
      );
    });

    test('hides nothing when no computer recorded the metric', () {
      expect(
        hiddenComputerMetrics(
          recorded: const {},
          state: onDc,
          others: const [{}, null],
        ),
        isEmpty,
      );
    });

    test('hides nothing on Calc', () {
      expect(
        hiddenComputerMetrics(
          recorded: const {},
          state: onCalc,
          others: const [
            {ComputerMetric.ndl, ComputerMetric.tts},
          ],
        ),
        isEmpty,
      );
    });

    test('hides nothing for a source not looked at', () {
      expect(
        hiddenComputerMetrics(
          recorded: null,
          state: onDc,
          others: const [
            {ComputerMetric.gtr},
          ],
        ),
        isEmpty,
      );
    });
  });

  group('canUseComputerMetric', () {
    test('is false when no computer shown recorded the metric', () {
      expect(
        canUseComputerMetric(
          ComputerMetric.tts,
          recorded: const {ComputerMetric.ndl},
          others: const [
            {ComputerMetric.cns},
          ],
        ),
        isFalse,
      );
    });

    test('is true when an overlaid computer recorded it', () {
      expect(
        canUseComputerMetric(
          ComputerMetric.tts,
          recorded: const {},
          others: const [
            {ComputerMetric.tts},
          ],
        ),
        isTrue,
      );
    });

    test('is true while unknown', () {
      expect(
        canUseComputerMetric(ComputerMetric.cns, recorded: null, others: []),
        isTrue,
      );
    });
  });

  group('ComputerMetricLines', () {
    ProfileAnalysis recording(Set<ComputerMetric> metrics) =>
        ProfileAnalysis.empty().copyWith(
          recordedComputerMetrics: metrics,
          recordedTtsCurve: const [60, null],
        );

    test('hides what only another source recorded, for each source', () {
      final overlay = recording({ComputerMetric.ndl, ComputerMetric.tts});
      final lines = ComputerMetricLines(
        state: onDc,
        activeRecorded: const {ComputerMetric.ndl},
        overlays: [overlay, null],
      );

      expect(lines.hiddenActive, {ComputerMetric.tts});
      expect(lines.hidesActive(ComputerMetric.ndl), isFalse);
      expect(lines.hidesOverlay(overlay, ComputerMetric.tts), isFalse);
      expect(lines.overlayTts(overlay), [60, null]);
    });

    test("leaves out an overlay's line its computer did not record", () {
      final overlay = recording({ComputerMetric.ndl});
      final lines = ComputerMetricLines(
        state: onDc,
        activeRecorded: const {ComputerMetric.ndl, ComputerMetric.tts},
        overlays: [overlay],
      );

      expect(lines.overlayTts(overlay), isNull);
      expect(lines.overlayNdl(overlay), isNotNull);
    });

    test('changes its signature when a line is left out', () {
      final overlay = recording({ComputerMetric.ndl, ComputerMetric.tts});
      String signature(ProfileLegendState state) => ComputerMetricLines(
        state: state,
        activeRecorded: const {ComputerMetric.ndl},
        overlays: [overlay],
      ).signature;

      expect(signature(onDc), isNot(signature(onCalc)));
    });
  });

  test('drawnMetricValues pools every drawn value, skipping gaps', () {
    expect(
      drawnMetricValues(
        const [1, null, 3],
        const [
          [7, null],
          null,
        ],
      ),
      [1, 3, 7],
    );
  });
}
