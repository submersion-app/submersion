import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';

void main() {
  final valid = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'The chart stays blank.',
  );

  group('ProblemReportDraft', () {
    test('starts as an empty bug report with its own ID and token', () {
      final a = ProblemReportDraft.create();
      final b = ProblemReportDraft.create();

      expect(a.kind, ReportKind.bug);
      expect(a.isEmpty, isTrue);
      expect(a.unconfirmed, isEmpty);
      expect(a.reportId, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(a.token, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(a.reportId, isNot(b.reportId));
      expect(a.token, isNot(b.token));
    });

    test('is not empty once any field holds text', () {
      final draft = ProblemReportDraft.create();

      expect(draft.copyWith(title: '  ').isEmpty, isTrue);
      expect(draft.copyWith(steps: ['', ' ']).isEmpty, isTrue);
      expect(draft.copyWith(steps: ['Open a dive']).isEmpty, isFalse);
      expect(draft.copyWith(expected: 'A chart').isEmpty, isFalse);
      expect(draft.copyWith(githubUsername: 'octo').isEmpty, isFalse);
      expect(draft.copyWith(includeLog: true).isEmpty, isTrue);
    });

    test('knows no log when an earlier version saved it', () {
      final json = valid.withUnconfirmed([
        (
          title: 'Sent',
          fingerprint: 'abc',
          textHash: 'def',
          hasLog: true,
          sentAt: null,
        ),
      ]).toJson()..remove('includeLog');
      (json['unconfirmed'] as List).first
        ..remove('hasLog')
        ..remove('sentAt');
      final draft = ProblemReportDraft.fromJson(json);

      expect(draft.includeLog, isFalse);
      expect(draft.unconfirmed.single.hasLog, isFalse);
      expect(draft.unconfirmed.single.sentAt, isNull);
    });

    test('the log is not part of the text', () {
      final draft = valid.copyWith(includeLog: true);

      expect(draft.hasSameText(valid), isTrue);
      expect(draftFingerprint(draft), draftFingerprint(valid));
      expect(draft.asNewReport().includeLog, isTrue);
      expect(draft.copyWith(title: 'x').includeLog, isTrue);
    });

    test('survives a JSON round trip with every field', () {
      final draft = valid
          .copyWith(
            kind: ReportKind.change,
            steps: ['One', 'Two'],
            expected: 'A chart',
            githubUsername: 'octo-cat',
            includeLog: true,
          )
          .withUnconfirmed([
            (
              title: 'Sent',
              fingerprint: 'abc',
              textHash: 'def',
              hasLog: false,
              sentAt: null,
            ),
          ]);

      final json = jsonDecode(jsonEncode(draft.toJson()));
      final back = ProblemReportDraft.fromJson(json as Map<String, dynamic>);

      expect(back.toJson(), draft.toJson());
      expect(back.kind, ReportKind.change);
      expect(back.steps, ['One', 'Two']);
      expect(back.reportId, draft.reportId);
      expect(back.token, draft.token);
      expect(back.unconfirmed, [
        (
          title: 'Sent',
          fingerprint: 'abc',
          textHash: 'def',
          hasLog: false,
          sentAt: null,
        ),
      ]);
    });
  });

  // Another tab compares the sends to tell which ones it has not seen.
  test('a send is the same after storage, time included', () {
    final sends = [
      (
        title: 'Sent',
        fingerprint: 'abc',
        textHash: 'def',
        hasLog: true,
        sentAt: DateTime.now().toUtc(),
      ),
    ];
    final json = jsonEncode(
      ProblemReportDraft.create().withUnconfirmed(sends).toJson(),
    );
    final back = ProblemReportDraft.fromJson(
      jsonDecode(json) as Map<String, dynamic>,
    );
    expect(back.unconfirmed, sends);
  });

  // Another browser tab knows the draft by this (issue #5979).
  test('a draft keeps its identity under a new report ID', () {
    final draft = ProblemReportDraft.create().copyWith(title: 'Chart');
    final next = draft.asNewReport().copyWith(title: 'Chart is empty');

    expect(next.reportId, isNot(draft.reportId));
    expect(next.token, isNot(draft.token));
    expect(next.draftId, draft.draftId);
    expect(ProblemReportDraft.fromJson(next.toJson()).draftId, draft.draftId);
    expect(ProblemReportDraft.create().draftId, isNot(draft.draftId));
  });

  group('validateDraft', () {
    test('accepts a title and a description alone', () {
      expect(validateDraft(valid), isEmpty);
    });

    test('reports a blank title and description as missing', () {
      expect(validateDraft(valid.copyWith(title: ' ', description: '\n')), {
        ReportField.title: FieldProblem.missing,
        ReportField.description: FieldProblem.missing,
      });
    });

    test('counts code points, so an emoji is one character', () {
      final diver = String.fromCharCode(0x1F93F);

      expect(validateDraft(valid.copyWith(title: diver * 120)), isEmpty);
      expect(validateDraft(valid.copyWith(title: diver * 121)), {
        ReportField.title: FieldProblem.tooLong,
      });
    });

    test('holds each field to its limit', () {
      expect(
        validateDraft(
          valid.copyWith(
            description: 'a' * 10000,
            steps: List.filled(20, 'a' * 500),
            expected: 'a' * 2000,
          ),
        ),
        isEmpty,
      );
      expect(validateDraft(valid.copyWith(description: 'a' * 10001)), {
        ReportField.description: FieldProblem.tooLong,
      });
      expect(validateDraft(valid.copyWith(steps: ['a' * 501])), {
        ReportField.steps: FieldProblem.tooLong,
      });
      expect(validateDraft(valid.copyWith(steps: List.filled(21, 'a'))), {
        ReportField.steps: FieldProblem.tooLong,
      });
      expect(validateDraft(valid.copyWith(expected: 'a' * 2001)), {
        ReportField.expected: FieldProblem.tooLong,
      });
    });

    test('checks the GitHub username format', () {
      for (final good in ['octo-cat', '@octo-cat', ' octo ', 'a' * 39, '']) {
        expect(
          validateDraft(valid.copyWith(githubUsername: good)),
          isEmpty,
          reason: good,
        );
      }
      for (final bad in ['-a', 'a-', 'a--b', 'a_b', 'a' * 40, '@']) {
        expect(validateDraft(valid.copyWith(githubUsername: bad)), {
          ReportField.githubUsername: FieldProblem.badFormat,
        }, reason: bad);
      }
    });

    test('ignores the hidden bug fields of a change request', () {
      expect(
        validateDraft(
          valid.copyWith(
            kind: ReportKind.change,
            steps: ['a' * 501],
            expected: 'a' * 2001,
          ),
        ),
        isEmpty,
      );
    });
  });
}
