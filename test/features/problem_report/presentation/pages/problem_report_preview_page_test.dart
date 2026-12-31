import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';

import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

void main() {
  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays <b>blank</b>.',
    steps: ['Import', 'Open the dive'],
    expected: 'A chart',
    githubUsername: 'octo-cat',
  );

  late ProblemReportHarness harness;
  setUp(
    () =>
        harness = ProblemReportHarness(store: MemoryReportStore(draft: draft)),
  );

  Future<void> open(WidgetTester tester, {Size? size, double scale = 1}) =>
      harness.pump(
        tester,
        path: ProblemReportPaths.preview,
        size: size ?? const Size(400, 2000),
        textScale: scale,
      );

  Future<void> agreeAndSend(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send report'));
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows everything that becomes public and sends nothing', (
    tester,
  ) async {
    await open(tester);

    final report = formatReport(draft, fakeEnvironment);
    expect(find.text('Chart is empty'), findsOneWidget);
    expect(find.text('It stays <b>blank</b>.'), findsOneWidget);
    expect(find.text('1. Import\n2. Open the dive'), findsOneWidget);
    expect(find.text('A chart'), findsOneWidget);
    expect(find.text('Submersion 1.8.9.10192\nandroid 16'), findsOneWidget);
    for (final section in report.sections) {
      expect(find.text(section.heading), findsOneWidget);
    }
    expect(find.text(report.footer), findsOneWidget);
    expect(report.footer, contains(reportReference(draft.reportId)));
    expect(report.footer, contains('@octo-cat'));
    expect(find.text('Not public'), findsOneWidget);
    expect(harness.relay.sends, isEmpty);
    expect(harness.relay.statusCalls, 0);
  });

  testWidgets('links to the privacy policy', (tester) async {
    await open(tester);

    await tester.tap(find.text('Privacy policy'));

    expect(harness.opened.single.path, endsWith('/PRIVACY.md'));
  });

  testWidgets('asks for agreement before it sends', (tester) async {
    await open(tester);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Tick this box before you send'), findsOneWidget);
    expect(harness.relay.sends, isEmpty);

    await agreeAndSend(tester);
    expect(harness.relay.sends, hasLength(1));
    expect(harness.relay.targets.single, isA<TargetUndecided>());
  });

  testWidgets('confirms with a link to open and copy', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester);
    await agreeAndSend(tester);

    expect(find.text('Report sent'), findsOneWidget);
    expect(find.text('Preview'), findsNothing);
    expect(find.textContaining('#6071'), findsOneWidget);
    await tester.tap(find.text('Open on GitHub'));
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    const url = 'https://github.com/submersion-app/submersion/issues/6071';
    expect(harness.opened.single.toString(), url);
    expect(copied, [url]);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('keeps text that was edited after a lost answer', (tester) async {
    harness = ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.withUnconfirmed([
          (
            title: 'First',
            fingerprint: 'other',
            textHash: 'first',
            hasLog: false,
            sentAt: null,
          ),
        ]),
      ),
    );
    harness.relay.found = fakePublished(6071);
    await harness.pump(tester);
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    await agreeAndSend(tester);

    expect(find.text('Report sent'), findsNothing);
    expect(find.text('Earlier version already public'), findsOneWidget);
    expect(find.textContaining('#6071'), findsOneWidget);
    expect(harness.relay.sends, isEmpty);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Report a problem'), findsOneWidget);
    expect(find.text('Chart is empty'), findsOneWidget);
  });

  testWidgets('leads back when the report is not complete', (tester) async {
    harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft.copyWith(title: ' ')),
    );
    await open(tester);

    expect(find.text('Home'), findsOneWidget);
    expect(harness.relay.sends, isEmpty);
  });

  testWidgets('leads back when there is nothing to preview', (tester) async {
    harness = ProblemReportHarness();
    await open(tester);

    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('sends nothing that could not be saved first', (tester) async {
    await open(tester);
    harness.store.isDiskFull = true;
    await agreeAndSend(tester);

    expect(harness.relay.sends, isEmpty);
    expect(find.textContaining('could not be saved'), findsOneWidget);

    harness.store.isDiskFull = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Report sent'), findsOneWidget);
  });

  testWidgets('cannot be left while the report is on its way', (tester) async {
    final answer = Completer<SendResult>();
    harness.relay.onSend = (_) => answer.future;
    await open(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Send report'));
    await tester.pump();

    expect(find.text('Sending report'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Sending report'), findsOneWidget);

    answer.complete(fakePublished(6071, text: harness.store.data.draft));
    await tester.pumpAndSettle();
    expect(find.text('Report sent'), findsOneWidget);
  });

  group('similar issues', () {
    setUp(() {
      harness.relay.onSend = (_) async =>
          SendNeedsChoice([fakeSimilar(1), fakeSimilar(2)]);
    });

    testWidgets('can be opened, joined or passed over', (tester) async {
      await open(tester);
      await agreeAndSend(tester);
      expect(find.text('Already reported?'), findsOneWidget);
      expect(find.text('Preview'), findsNothing);
      expect(find.textContaining('Similar issue 1'), findsOneWidget);

      await tester.tap(find.text('Open').first);
      expect(harness.opened.single.path, endsWith('/issues/1'));

      await tester.tap(find.text('This is my problem').last);
      await tester.pumpAndSettle();
      expect((harness.relay.targets.last as TargetComment).issueNumber, 2);

      harness.relay.onSend = null;
      await tester.tap(find.text('Send as a new report'));
      await tester.pumpAndSettle();
      expect(harness.relay.targets.last, isA<TargetNewIssue>());
      expect(find.text('Report sent'), findsOneWidget);
    });

    testWidgets('a report added to one is confirmed as such', (tester) async {
      await open(tester);
      await agreeAndSend(tester);
      harness.relay.onSend = (draft) async {
        final sent = fakePublished(2, text: draft);
        return SendPublished(
          issueNumber: sent.issueNumber,
          issueUrl: sent.issueUrl,
          isComment: true,
          textHash: sent.textHash,
        );
      };

      await tester.tap(find.text('This is my problem').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('added to issue #2'), findsOneWidget);
      expect(harness.store.data.sent.single.isComment, isTrue);
    });

    testWidgets('are not called unpublished after a lost answer', (
      tester,
    ) async {
      await open(tester);
      await agreeAndSend(tester);
      expect(find.textContaining('Nothing is published yet'), findsOneWidget);
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.offline, resultUnknown: true);

      await tester.tap(find.text('Send as a new report'));
      await tester.pumpAndSettle();

      expect(find.textContaining('may or may not have been'), findsOneWidget);
      expect(find.textContaining('Nothing is published yet'), findsNothing);
    });

    testWidgets('one that was closed meanwhile goes', (tester) async {
      await open(tester);
      await agreeAndSend(tester);
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.targetClosed);

      await tester.tap(find.text('This is my problem').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('has been closed'), findsOneWidget);
      expect(find.textContaining('Similar issue 1'), findsNothing);
      expect(find.textContaining('Similar issue 2'), findsOneWidget);
      expect(find.text('Send as a new report'), findsOneWidget);
    });
  });

  group('a failed send', () {
    const messages = {
      RelayError.invalid: 'not accepted',
      RelayError.rateLimited: 'Too many reports',
      RelayError.blocked: 'no longer accepted',
      RelayError.textMismatch: 'Update the app',
      RelayError.targetClosed: 'has been closed',
      RelayError.githubUnavailable: 'GitHub cannot be reached',
      RelayError.offline: 'Check your connection',
      RelayError.unexpected: 'Something went wrong',
    };
    const canRetry = {
      RelayError.githubUnavailable,
      RelayError.offline,
      RelayError.unexpected,
    };
    for (final MapEntry(key: error, value: message) in messages.entries) {
      testWidgets('explains ${error.name}', (tester) async {
        harness.relay.onSend = (_) => throw RelayException(error);
        await open(tester);
        await agreeAndSend(tester);

        expect(find.textContaining(message), findsOneWidget);
        expect(
          find.text('Retry'),
          canRetry.contains(error) ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.text('Open GitHub instead'));
        expect(harness.opened.single.toString(), reportIssueUrl);
        expect(harness.store.data.draft?.title, 'Chart is empty');
      });
    }

    // Otherwise the diver opens GitHub and reports the same thing again.
    for (final error in canRetry) {
      testWidgets('may have sent the report after ${error.name}', (
        tester,
      ) async {
        harness.relay.onSend = (_) =>
            throw RelayException(error, resultUnknown: true);
        await open(tester);
        await agreeAndSend(tester);

        expect(find.textContaining('may or may not have been'), findsOneWidget);
      });
    }

    testWidgets('names an unknown GitHub user', (tester) async {
      harness.relay.onSend = (_) => throw const RelayException(
        RelayError.invalid,
        field: 'githubUsername',
      );
      await open(tester);
      await agreeAndSend(tester);

      expect(find.textContaining('GitHub has no user'), findsOneWidget);
    });

    testWidgets('is not repeated without agreement', (tester) async {
      harness.relay.offline = true;
      await open(tester);
      await agreeAndSend(tester);
      harness.relay.offline = false;

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Tick this box before you send'), findsOneWidget);
      expect(harness.relay.sends, isEmpty);
    });

    testWidgets('is forgotten by the next visit', (tester) async {
      await harness.pump(tester);
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      harness.relay.offline = true;
      await agreeAndSend(tester);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsNothing);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    });

    testWidgets('can be repeated', (tester) async {
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.offline, resultUnknown: true);
      await open(tester);
      await agreeAndSend(tester);

      harness.relay.onSend = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Report sent'), findsOneWidget);
    });
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    harness = ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(description: 'x' * 5000, title: 'y' * 120),
      ),
    );
    harness.relay.onSend = (_) async => SendNeedsChoice([
      for (var i = 0; i < 5; i++)
        SimilarIssue(
          number: 10000 + i,
          title: 'A very long title of an issue ' * 5,
          url: Uri.parse(
            'https://github.com/submersion-app/submersion/issues/1',
          ),
        ),
    ]);

    await open(tester, size: const Size(320, 700), scale: 2);
    expect(tester.takeException(), isNull);
    await agreeAndSend(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('This is my problem'), findsNWidgets(5));
  });
}
