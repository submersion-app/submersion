import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';

/// The cases the relay runs too. Their results were worked out separately from
/// this code, so a change here that alters the public text fails.
final _cases = [
  for (final name in ['format_v1.json', 'format_v2.json'])
    ...(jsonDecode(
              File(
                p.join('test', 'fixtures', 'problem_report', name),
              ).readAsStringSync(),
            )
            as List)
        .cast<Map<String, dynamic>>(),
];

void main() {
  group('formatReport matches the shared case', () {
    for (final c in _cases) {
      test(c['name'] as String, () {
        final input = c['input'] as Map<String, dynamic>;
        final env = c['environment'] as Map<String, dynamic>;

        final report = formatReport(
          ProblemReportDraft.fromJson({...input, 'token': ''}),
          ReportEnvironment(
            appVersion: env['appVersion'] as String,
            platform: env['platform'] as String,
            osVersion: env['osVersion'] as String,
          ),
          hasLog: input['hasLog'] as bool? ?? false,
        );

        expect(report.title, c['title']);
        expect(report.body, c['body']);
        expect(report.hash, c['hash']);
      });
    }
  });

  test('a report without a log stays on the format every relay knows', () {
    expect(reportFormatVersionFor(hasLog: false), 1);
    expect(reportFormatVersionFor(hasLog: true), 2);
  });

  test('a change request leaves out the hidden bug fields', () {
    final report = formatReport(
      ProblemReportDraft.create().copyWith(
        kind: ReportKind.change,
        title: 'Add a filter',
        description: 'Filter night dives.',
        steps: ['hidden step'],
        expected: 'hidden result',
      ),
      const ReportEnvironment(
        appVersion: '1.8.9.1',
        platform: 'ios',
        osVersion: '26.6',
      ),
    );

    expect(report.body, contains('Filter night dives.'));
    expect(report.body, isNot(contains('hidden')));
  });

  test('the reference is the first 12 digits of the report ID', () {
    expect(
      reportReference('1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d'),
      'R-1A2B3C4D5E6F',
    );
  });
}
