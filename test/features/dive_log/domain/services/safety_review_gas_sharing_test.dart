import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';

/// Issue #5709: each gas sharing period is an info finding over its span.
void main() {
  List<SafetyFinding> review(List<GasSharingPeriod> periods) =>
      const SafetyReviewService()
          .review(
            diveId: 'd1',
            analysis: ProfileAnalysis.empty(),
            now: DateTime.utc(2026, 12, 13),
            gasSharing: periods,
          )
          .where((f) => f.ruleId == SafetyRuleId.gasSharing)
          .toList();

  test('a period is an info finding that carries the rate ratio', () {
    final findings = review(const [
      GasSharingPeriod(
        startTimestamp: 1200,
        endTimestamp: 1680,
        rateRatio: 2.1,
      ),
    ]);

    expect(findings, hasLength(1));
    expect(findings.single.severity, SafetySeverity.info);
    expect(findings.single.startTimestamp, 1200);
    expect(findings.single.endTimestamp, 1680);
    expect(findings.single.value, 2.1);
    expect(findings.single.engineVersion, SafetyReviewService.engineVersion);
  });

  test('no period, no finding', () {
    expect(review(const []), isEmpty);
  });

  test('the same period has the same id on every review', () {
    const period = GasSharingPeriod(
      startTimestamp: 1200,
      endTimestamp: 1680,
      rateRatio: 0,
    );
    expect(review(const [period]).single.id, review(const [period]).single.id);
  });
}
