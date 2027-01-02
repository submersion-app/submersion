import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

void main() {
  final sentAt = DateTime.utc(2026, 12, 30);
  SentReport report({required bool hasLog}) => SentReport(
    reportId: 'r',
    token: 't',
    title: 'Chart is empty',
    issueNumber: 1,
    issueUrl: Uri.parse(
      'https://github.com/submersion-app/submersion/issues/1',
    ),
    sentAt: sentAt,
    hasLog: hasLog,
  );

  test('the maintainers have the log for 90 days', () {
    final withLog = report(hasLog: true);
    expect(withLog.isLogStored(sentAt), isTrue);
    expect(withLog.isLogStored(sentAt.add(const Duration(days: 89))), isTrue);
    expect(withLog.isLogStored(sentAt.add(const Duration(days: 90))), isFalse);
    expect(report(hasLog: false).isLogStored(sentAt), isFalse);
  });

  test('the log survives storage, and an earlier version had none', () {
    final json = report(hasLog: true).toJson();
    expect(SentReport.fromJson(json).hasLog, isTrue);
    expect(SentReport.fromJson(json..remove('hasLog')).hasLog, isFalse);
    expect(
      report(hasLog: true).copyWith(state: SentReportState.closed).hasLog,
      isTrue,
    );
  });
}
