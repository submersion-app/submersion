import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/pages/my_reports_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

void main() {
  Future<void> open(WidgetTester tester, ProblemReportHarness harness) =>
      harness.pump(
        tester,
        path: ProblemReportPaths.myReports,
        size: const Size(400, 800),
      );

  testWidgets('lists reports with date, number and state', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(
        sent: [
          sentReport(3),
          sentReport(2, state: SentReportState.closed),
        ],
      ),
    );
    harness.relay.states = {'token-3': SentReportState.open};
    await open(tester, harness);

    expect(
      tester.getTopLeft(find.text('Report 3')).dy,
      lessThan(tester.getTopLeft(find.text('Report 2')).dy),
    );
    expect(find.textContaining('#3'), findsOneWidget);
    expect(find.textContaining('2026'), findsNWidgets(2));
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Closed'), findsOneWidget);
    expect(find.byIcon(Icons.adjust), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

    await tester.tap(find.text('Report 3'));
    expect(harness.opened.single.path, endsWith('/issues/3'));
  });

  testWidgets('asks for the current state once when opened', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(sent: [sentReport(3)]),
    );
    harness.relay.states = {'token-3': SentReportState.closed};
    await open(tester, harness);

    expect(find.text('Closed'), findsOneWidget);
    expect(harness.relay.statusCalls, 1);
  });

  testWidgets('says when it shows the last known state', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(sent: [sentReport(3)]),
    );
    harness.relay.offline = true;
    await open(tester, harness);

    expect(find.text('Open'), findsOneWidget);
    expect(find.textContaining('last known one'), findsOneWidget);
  });

  testWidgets('removes a report after explaining what stays', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(sent: [sentReport(3)]),
    );
    await open(tester, harness);

    Future<void> remove() async {
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(find.textContaining('stays on GitHub'), findsOneWidget);
      expect(find.textContaining('privacy@submersion.app'), findsOneWidget);
      expect(find.textContaining('30 more days'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
    }

    harness.relay.offline = true;
    await remove();
    expect(find.text('Report 3'), findsOneWidget);
    expect(find.textContaining('could not be removed'), findsOneWidget);

    harness.relay.offline = false;
    await remove();
    expect(harness.relay.deleted, ['token-3']);
    expect(find.text('Report 3'), findsNothing);
    expect(find.textContaining('have not sent a report'), findsOneWidget);
  });

  testWidgets('keeps a report whose removal could not be saved', (
    tester,
  ) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(sent: [sentReport(3)]),
    );
    await open(tester, harness);
    harness.store.isDiskFull = true;
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Report 3'), findsOneWidget);
    expect(find.textContaining('Free up some storage'), findsOneWidget);

    harness.store.isDiskFull = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(harness.store.data.sent, isEmpty);
    expect(find.text('Report 3'), findsNothing);
  });

  testWidgets('removes nothing when the diver cancels', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(sent: [sentReport(3)]),
    );
    await open(tester, harness);

    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(harness.relay.deleted, isEmpty);
    expect(find.text('Report 3'), findsOneWidget);
  });

  // Another tab's draft took the place of a report whose answer was lost.
  group('a report whose answer was lost', () {
    late ProblemReportHarness harness;
    setUp(() {
      harness = ProblemReportHarness(
        store: MemoryReportStore(
          unsettled: const [
            UnsettledReport(
              reportId: 'lost',
              token: 'lost-token',
              sends: [
                (
                  title: 'First try',
                  fingerprint: 'a',
                  textHash: 'a',
                  hasLog: false,
                  sentAt: null,
                ),
                (
                  title: 'Chart is empty',
                  fingerprint: 'b',
                  textHash: 'b',
                  hasLog: false,
                  sentAt: null,
                ),
              ],
            ),
          ],
        ),
      );
    });

    testWidgets('is listed while nobody knows it', (tester) async {
      await open(tester, harness);

      expect(find.text('Chart is empty'), findsOneWidget);
      expect(find.textContaining('Not confirmed'), findsOneWidget);
      expect(find.textContaining('have not sent a report'), findsNothing);
      expect(find.textContaining('last known one'), findsNothing);
    });

    testWidgets('is listed offline, with a notice', (tester) async {
      harness.relay.offline = true;
      await open(tester, harness);

      expect(find.textContaining('Not confirmed'), findsOneWidget);
      expect(find.textContaining('have not sent a report'), findsNothing);
      expect(find.textContaining('last known one'), findsOneWidget);
    });

    testWidgets('becomes a sent report once it is found', (tester) async {
      harness.relay
        ..found = fakePublished(6071)
        ..states = {'lost-token': SentReportState.closed};
      await open(tester, harness);

      expect(find.textContaining('Not confirmed'), findsNothing);
      expect(find.text('#6071'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
    });

    testWidgets('can be removed', (tester) async {
      await open(tester, harness);

      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may already be public'), findsOneWidget);
      expect(find.textContaining('privacy@submersion.app'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();

      expect(harness.relay.deleted, ['lost-token']);
      expect(harness.store.data.unsettled, isEmpty);
      expect(find.textContaining('have not sent a report'), findsOneWidget);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await harness.pump(
        tester,
        path: ProblemReportPaths.myReports,
        size: const Size(320, 640),
        textScale: 2,
        locale: const Locale('de'),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Chart is empty'), findsOneWidget);
    });
  });

  // Finding out what became of it must not take another send.
  group('a draft whose send got no answer', () {
    final draft = ProblemReportDraft.create()
        .copyWith(title: 'Edited since', description: 'It stays blank.')
        .withUnconfirmed(const [
          (
            title: 'Chart is empty',
            fingerprint: 'a',
            textHash: 'a',
            hasLog: false,
            sentAt: null,
          ),
        ]);

    testWidgets('is listed and opens in the form', (tester) async {
      final harness = ProblemReportHarness(
        store: MemoryReportStore(draft: draft, sent: [sentReport(3)]),
      );
      harness.relay.states = {'token-3': SentReportState.open};
      await open(tester, harness);

      expect(find.textContaining('Not confirmed'), findsOneWidget);
      // Only the sent one: this one still has a text that would go too.
      expect(find.byTooltip('Remove'), findsOneWidget);

      await tester.tap(find.text('Chart is empty'));
      await tester.pumpAndSettle();
      expect(find.byType(ProblemReportPage), findsOneWidget);
      expect(find.text('Edited since'), findsOneWidget);
      expect(harness.relay.sends, isEmpty);
    });

    // A browser's Back button leads here from the form during a send.
    testWidgets('is not denied while it is sent again', (tester) async {
      final harness = ProblemReportHarness(
        store: MemoryReportStore(draft: draft),
      );
      await open(tester, harness);
      final answer = Completer<SendResult>();
      harness.relay.onSend = (_) => answer.future;

      final notifier = ProviderScope.containerOf(
        tester.element(find.byType(MyReportsPage)),
      ).read(problemReportNotifierProvider.notifier);
      final send = notifier.send(const TargetUndecided());
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('have not sent a report'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      answer.complete(fakePublished(6071));
      await send;
      await tester.pumpAndSettle();
      expect(find.text('#6071'), findsOneWidget);
    });

    testWidgets('becomes a sent report once it is found', (tester) async {
      final harness = ProblemReportHarness(
        store: MemoryReportStore(draft: draft),
      );
      harness.relay
        ..found = fakePublished(6071)
        ..states = {draft.token: SentReportState.open};
      await open(tester, harness);

      expect(find.text('#6071'), findsOneWidget);
      expect(find.textContaining('Not confirmed'), findsNothing);
      expect(harness.relay.sends, isEmpty);
      expect(harness.store.data.draft?.title, 'Edited since');
    });
  });

  testWidgets('builds only what is on screen of 200 reports', (tester) async {
    await open(
      tester,
      ProblemReportHarness(
        store: MemoryReportStore(
          sent: [for (var i = 200; i > 0; i--) sentReport(i)],
        ),
      ),
    );

    expect(find.text('Report 200'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    await tester.scrollUntilVisible(find.text('Report 1'), 2000);
    expect(find.text('Report 1'), findsOneWidget);
  });
}
