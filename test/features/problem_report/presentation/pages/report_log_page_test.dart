import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/report_log_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_log_switch.dart';

import '../../../../helpers/test_app.dart';
import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

const _key = 'sO7nOAbtAu64MMnGCAQWi4U85ml6Ilj33LWuZB5rhGE=';
const _publicLine = 'Debug log: sent privately to the maintainers';
const _logConsent = 'I agree to send this debug log to the maintainers';
const _publishConsent = 'I agree to publish this report';

/// Everything about the debug log that the diver sees.
void main() {
  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays blank.',
    includeLog: true,
  );

  ProblemReportHarness harnessFor(
    ProblemReportDraft draft, {
    List<String> logKeys = const [_key],
    bool isDebugMode = false,
    bool isDemo = false,
  }) => ProblemReportHarness(
    store: MemoryReportStore(draft: draft),
    logKeys: logKeys,
    isDebugMode: isDebugMode,
    isDemo: isDemo,
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  // Why there is no log to send, as the pages word it.
  final noLog = <String, Future<DebugLogSnapshot> Function()>{
    'debug log is empty': () async =>
        const DebugLogSnapshot(text: 'h', lineCount: 0, bytes: 1),
    'debug log could not be prepared': () async => throw StateError('locked'),
  };

  group('the switch', () {
    final off = draft.copyWith(includeLog: false);
    final theSwitch = find.byType(SwitchListTile);

    testWidgets('is hidden while nobody could read a log', (tester) async {
      await harnessFor(off, logKeys: const []).pump(tester);
      expect(theSwitch, findsNothing);
    });

    testWidgets('is hidden in the sample logbook, as is a log chosen before', (
      tester,
    ) async {
      final harness = harnessFor(draft, isDemo: true);
      await harness.pump(tester);
      expect(theSwitch, findsNothing);

      await tapText(tester, 'Preview');
      expect(find.text(_publishConsent), findsOneWidget);
      expect(find.text(_logConsent), findsNothing);
      expect(find.textContaining('debug log could not'), findsNothing);
      expect(harness.logReads, 0);
      expect(harness.store.data.draft?.includeLog, isTrue);
    });

    testWidgets('is off at first and remembers the choice', (tester) async {
      final harness = harnessFor(off);
      await harness.pump(tester);
      expect(tester.widget<SwitchListTile>(theSwitch).value, isFalse);
      expect(find.textContaining('Debug mode is off'), findsNothing);

      await tapText(tester, 'Include debug log');
      await tester.pump(const Duration(seconds: 1));

      expect(harness.store.data.draft?.includeLog, isTrue);
      expect(harness.logReads, 0);
    });

    testWidgets('is off once the preview has left the log out', (tester) async {
      await harnessFor(draft).pump(tester);
      expect(tester.widget<SwitchListTile>(theSwitch).value, isTrue);
      await tapText(tester, 'Preview');
      await tapText(tester, 'Send without the log');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(theSwitch).value, isFalse);
    });

    testWidgets('is hidden by a change request, which keeps it', (
      tester,
    ) async {
      final harness = harnessFor(draft);
      await harness.pump(tester);
      await tapText(tester, 'Change request');
      expect(theSwitch, findsNothing);

      await tapText(tester, 'Preview');
      expect(find.text('Private debug log'), findsNothing);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(harness.logReads, 0);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapText(tester, 'Bug');
      expect(tester.widget<SwitchListTile>(theSwitch).value, isTrue);
    });

    testWidgets('turns on debug mode and says what to do next', (tester) async {
      await harnessFor(draft).pump(tester);
      expect(find.textContaining('Debug mode is off'), findsOneWidget);

      await tapText(tester, 'Turn on');

      expect(find.textContaining('Debug mode is off'), findsNothing);
      expect(find.textContaining('Now repeat the problem'), findsOneWidget);
    });

    testWidgets('gives no advice while debug mode is on', (tester) async {
      await harnessFor(draft, isDebugMode: true).pump(tester);
      expect(find.byIcon(Icons.info_outline), findsNothing);
    });

    testWidgets('says how far back the log goes in a browser', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: [fakeDebugMode(isOn: true)],
          child: ReportLogSwitch(
            value: true,
            onChanged: (_) {},
            isBrowser: true,
          ),
        ),
      );
      expect(find.textContaining('since this page was opened'), findsOneWidget);
    });
  });

  group('the preview', () {
    late ProblemReportHarness harness;
    setUp(() => harness = harnessFor(draft));

    Future<void> open(WidgetTester tester) =>
        harness.pump(tester, path: ProblemReportPaths.preview);

    testWidgets('tells what the log holds and who reads it', (tester) async {
      await open(tester);

      expect(find.text('Private debug log'), findsOneWidget);
      expect(find.textContaining('90 days'), findsOneWidget);
      expect(find.textContaining('2 lines\n408 KB\n'), findsOneWidget);
      expect(find.textContaining(' to '), findsWidgets);
      expect(find.textContaining(_publicLine), findsOneWidget);
    });

    testWidgets('needs both boxes, and none is ticked', (tester) async {
      await open(tester);
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((b) => b.value),
        [false, false],
      );

      await tapText(tester, _publishConsent);
      await tapText(tester, 'Send report');
      expect(harness.relay.sends, isEmpty);
      expect(find.text('Tick this box before you send'), findsOneWidget);

      await tapText(tester, _logConsent);
      await tapText(tester, 'Send report');
      expect(harness.relay.logs.single, isNotNull);
      expect(
        find.text('The debug log was sent privately to the maintainers.'),
        findsOneWidget,
      );
    });

    testWidgets('sends nothing before the log can be read', (tester) async {
      final log = Completer<DebugLogSnapshot>();
      harness.readLog = () => log.future;
      await harness.pumpWithoutSettling(
        tester,
        path: ProblemReportPaths.preview,
      );
      final send = find.widgetWithText(FilledButton, 'Send report');
      expect(find.text('Preparing the log'), findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      log.complete(fakeLog());
      await tester.pumpAndSettle();
      expect(find.text('Read the log'), findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
    });

    testWidgets('a later visit asks again and reads the log again', (
      tester,
    ) async {
      await harness.pump(tester);
      await tapText(tester, 'Preview');
      final reads = harness.logReads;
      await tapText(tester, _publishConsent);
      await tapText(tester, _logConsent);
      await tester.pageBack();
      await tester.pumpAndSettle();
      harness.readLog = () async => fakeLog(['h', 'a', 'b', 'c']);
      await tapText(tester, 'Preview');

      expect(harness.logReads, reads + 1);
      expect(find.textContaining('3 lines'), findsOneWidget);
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((b) => b.value),
        [false, false],
      );
    });

    Future<void> goTo(WidgetTester tester, String path) async {
      GoRouter.of(tester.element(find.byType(Scaffold).last)).go(path);
      await tester.pumpAndSettle();
    }

    for (final path in [ProblemReportPaths.preview, ProblemReportPaths.log]) {
      testWidgets('reads the log again when $path is opened by its address', (
        tester,
      ) async {
        await harness.pump(
          tester,
          path: ProblemReportPaths.preview,
          byAddress: true,
        );
        expect(harness.logReads, 1);
        await goTo(tester, '/');
        harness.readLog = () async => fakeLog(['h', 'Later line', 'b', 'c']);
        await goTo(tester, path);
        if (path == ProblemReportPaths.log) {
          expect(find.text('Later line'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
        }

        expect(find.textContaining('3 lines'), findsOneWidget);
      });
    }

    testWidgets('keeps the log of a send that waits for a choice', (
      tester,
    ) async {
      await harness.pump(
        tester,
        path: ProblemReportPaths.preview,
        byAddress: true,
      );
      harness.relay.onSend = (_) async => SendNeedsChoice([fakeSimilar(12)]);
      await tapText(tester, _publishConsent);
      await tapText(tester, _logConsent);
      await tapText(tester, 'Send report');
      final reads = harness.logReads;
      await goTo(tester, '/');
      await goTo(tester, ProblemReportPaths.preview);

      expect(harness.state(tester).phase, SendPhase.choosing);
      expect(harness.logReads, reads);
    });

    testWidgets('never shows the last log when the next one fails', (
      tester,
    ) async {
      await harness.pump(tester);
      await tapText(tester, 'Preview');
      await tester.pageBack();
      await tester.pumpAndSettle();
      harness.readLog = () async => throw StateError('locked');
      await tapText(tester, 'Preview');

      expect(find.textContaining('could not be prepared'), findsOneWidget);
      expect(find.text('Read the log'), findsNothing);
      expect(find.textContaining(_publicLine), findsNothing);
    });

    for (final MapEntry(key: reason, value: readLog) in noLog.entries) {
      testWidgets('a preview where the $reason holds nothing up', (
        tester,
      ) async {
        harness.readLog = readLog;
        await open(tester);

        expect(find.textContaining(reason), findsOneWidget);
        expect(find.textContaining(_publicLine), findsNothing);
        await tapText(tester, _publishConsent);
        await tapText(tester, 'Send report');

        expect(harness.relay.logs, [null]);
        expect(find.text('Report sent'), findsOneWidget);
        expect(find.textContaining('debug log'), findsNothing);
      });
    }

    testWidgets('can leave the log out', (tester) async {
      await open(tester);
      await tapText(tester, 'Send without the log');

      expect(find.text('Private debug log'), findsNothing);
      expect(find.text(_logConsent), findsNothing);
      expect(find.textContaining(_publicLine), findsNothing);
      expect(harness.relay.sends, isEmpty);
      await tapText(tester, _publishConsent);
      await tapText(tester, 'Send report');
      expect(harness.relay.logs, [null]);
      expect(harness.store.data.sent.single.hasLog, isFalse);
    });

    for (final error in [RelayError.logRefused, RelayError.offline]) {
      testWidgets('offers to go without the log after ${error.name}', (
        tester,
      ) async {
        harness.relay.onSend = (_) => throw RelayException(error);
        await open(tester);
        await tapText(tester, _publishConsent);
        await tapText(tester, _logConsent);
        await tapText(tester, 'Send report');
        final retry = error == RelayError.offline
            ? findsOneWidget
            : findsNothing;
        expect(find.text('Retry'), retry);

        harness.relay.onSend = null;
        await tester.ensureVisible(find.text('Send without the log').first);
        await tester.tap(find.text('Send without the log').first);
        await tester.pumpAndSettle();

        expect(harness.relay.logs.last, isNull);
        expect(harness.relay.logs, hasLength(2));
        expect(find.text('Report sent'), findsOneWidget);
      });
    }

    testWidgets('sends nothing without consent, only leaves the log out', (
      tester,
    ) async {
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.offline);
      await open(tester);
      await tapText(tester, _publishConsent);
      await tapText(tester, _logConsent);
      await tapText(tester, 'Send report');
      await tapText(tester, _publishConsent);

      await tester.ensureVisible(find.text('Send without the log').first);
      await tester.tap(find.text('Send without the log').first);
      await tester.pumpAndSettle();

      expect(harness.relay.sends, hasLength(1));
      expect(find.text('Private debug log'), findsNothing);
      expect(harness.state(tester).data.draft?.includeLog, isFalse);
    });

    testWidgets('offers it while choosing among similar issues too', (
      tester,
    ) async {
      harness.relay.onSend = (_) async => SendNeedsChoice([fakeSimilar(1)]);
      await open(tester);
      await tapText(tester, _publishConsent);
      await tapText(tester, _logConsent);
      await tapText(tester, 'Send report');
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.logRefused);
      await tapText(tester, 'Send as a new report');

      harness.relay.onSend = null;
      await tapText(tester, 'Send without the log');

      expect(harness.relay.logs, [isNotNull, isNotNull, isNull]);
      expect(harness.relay.targets.last, isA<TargetNewIssue>());
      expect(find.text('Report sent'), findsOneWidget);
    });

    testWidgets('says that a report arrived earlier without the log', (
      tester,
    ) async {
      final without = draft.copyWith(includeLog: false);
      harness = harnessFor(without);
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.offline, resultUnknown: true);
      await harness.pump(tester);
      await tapText(tester, 'Preview');
      await tapText(tester, _publishConsent);
      await tapText(tester, 'Send report');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tapText(tester, 'Preview');
      harness.relay.found = fakePublished(6071, text: without);
      await tapText(tester, _publishConsent);
      await tapText(tester, _logConsent);
      await tapText(tester, 'Send report');

      expect(harness.relay.logs, [null]);
      expect(
        find.textContaining('already arrived without the debug log'),
        findsOneWidget,
      );
    });

    testWidgets('does not offer that when no log was to go', (tester) async {
      harness = harnessFor(draft.copyWith(includeLog: false));
      harness.relay.onSend = (_) =>
          throw const RelayException(RelayError.offline);
      await open(tester);
      await tapText(tester, _publishConsent);
      await tapText(tester, 'Send report');
      expect(find.text('Send without the log'), findsNothing);
    });

    for (final locale in ['de', 'ar', 'ja']) {
      for (final width in [320.0, 1200.0]) {
        testWidgets('fits $width in $locale with large text', (tester) async {
          harness.relay.onSend = (_) =>
              throw const RelayException(RelayError.offline);
          await harness.pump(
            tester,
            size: Size(width, 800),
            textScale: 2,
            locale: Locale(locale),
          );
          expect(tester.takeException(), isNull);
          await harness.pump(
            tester,
            path: ProblemReportPaths.preview,
            size: Size(width, 800),
            textScale: 2,
            locale: Locale(locale),
          );
          for (final box in find.byType(CheckboxListTile).evaluate().toList()) {
            await tester.ensureVisible(find.byWidget(box.widget));
            await tester.tap(find.byWidget(box.widget));
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(find.byType(FilledButton));
          await tester.tap(find.byType(FilledButton));
          await tester.pumpAndSettle();
          expect(harness.relay.sends, hasLength(1));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('the reader', () {
    testWidgets('shows the text exactly as sent', (tester) async {
      final harness = harnessFor(draft);
      await harness.pump(tester, path: ProblemReportPaths.preview);
      await tapText(tester, 'Read the log');

      for (final line in fakeLog().text.split('\n')) {
        expect(find.text(line), findsOneWidget);
      }
      expect(harness.logReads, 1);
      expect(find.byType(SelectionArea), findsOneWidget);
    });

    testWidgets('finds lines regardless of case', (tester) async {
      await harnessFor(draft).pump(tester, path: ProblemReportPaths.log);
      await tester.enterText(find.byType(TextField), 'line');
      await tester.pumpAndSettle();
      expect(find.text('First line'), findsOneWidget);
      expect(find.text('Second LINE'), findsOneWidget);
      expect(find.text('=== log ==='), findsNothing);

      await tester.enterText(find.byType(TextField), 'nothing like it');
      await tester.pumpAndSettle();
      expect(find.text('No line contains this text'), findsOneWidget);
    });

    testWidgets('builds only what is on screen of 10,000 lines', (
      tester,
    ) async {
      final harness = harnessFor(draft)
        ..readLog = () async => fakeLog([
          for (var i = 0; i < 10000; i++) 'Line $i ${'word ' * 20}',
        ]);
      await harness.pump(
        tester,
        path: ProblemReportPaths.log,
        size: const Size(320, 700),
        textScale: 2,
        locale: const Locale('ar'),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Line ').evaluate().length, lessThan(40));
    });

    for (final MapEntry(key: reason, value: readLog) in noLog.entries) {
      testWidgets('says that the $reason', (tester) async {
        final harness = harnessFor(draft)..readLog = readLog;
        await harness.pump(tester, path: ProblemReportPaths.log);

        expect(find.textContaining(reason), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      });
    }

    testWidgets('leads to the form when there is no report', (tester) async {
      final harness = ProblemReportHarness(logKeys: const [_key]);
      await harness.pump(tester, path: ProblemReportPaths.log, byAddress: true);
      expect(find.byType(ProblemReportPage), findsOneWidget);
      expect(find.byType(ReportLogPage), findsNothing);
    });

    testWidgets('opened by its address, leads back to the preview', (
      tester,
    ) async {
      final harness = harnessFor(draft);
      await harness.pump(tester, path: ProblemReportPaths.log, byAddress: true);
      expect(find.text('First line'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Private debug log'), findsOneWidget);
    });
  });

  group('My reports', () {
    SentReport sent({required int daysAgo}) => SentReport(
      reportId: 'r',
      token: 't',
      title: 'Chart is empty',
      issueNumber: 12,
      issueUrl: Uri.parse(
        'https://github.com/submersion-app/submersion/issues/12',
      ),
      sentAt: DateTime.now().toUtc().subtract(Duration(days: daysAgo)),
      hasLog: true,
    );

    Future<void> open(WidgetTester tester, SentReport report) =>
        ProblemReportHarness(
          store: MemoryReportStore(sent: [report]),
        ).pump(tester, path: ProblemReportPaths.myReports);

    Future<void> remove(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
    }

    testWidgets('tells about a log the maintainers still have', (tester) async {
      await open(tester, sent(daysAgo: 80));
      expect(find.text('Debug log sent privately'), findsOneWidget);
      await remove(tester);
      expect(
        find.textContaining('The debug log is deleted at once.'),
        findsOneWidget,
      );
    });

    testWidgets('says nothing about one that has expired', (tester) async {
      await open(tester, sent(daysAgo: 91));
      expect(find.text('Debug log sent privately'), findsNothing);
      await remove(tester);
      expect(find.textContaining('debug log'), findsNothing);
    });

    testWidgets(
      'a log that may have arrived can be removed too',
      (tester) async {
        await ProblemReportHarness(
          store: MemoryReportStore(
            unsettled: const [
              UnsettledReport(
                reportId: 'r',
                token: 't',
                sends: [
                  (
                    title: 'Lost',
                    fingerprint: 'a',
                    textHash: 'b',
                    hasLog: true,
                    sentAt: null,
                  ),
                ],
              ),
            ],
          ),
        ).pump(tester, path: ProblemReportPaths.myReports);
        await remove(tester);
        expect(
          find.textContaining('The debug log is deleted at once.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('nor about one that may have arrived but has expired', (
      tester,
    ) async {
      await ProblemReportHarness(
        store: MemoryReportStore(
          unsettled: [
            UnsettledReport(
              reportId: 'r',
              token: 't',
              sends: [
                (
                  title: 'Lost',
                  fingerprint: 'a',
                  textHash: 'b',
                  hasLog: true,
                  sentAt: DateTime.now().toUtc().subtract(
                    const Duration(days: 91),
                  ),
                ),
              ],
            ),
          ],
        ),
      ).pump(tester, path: ProblemReportPaths.myReports);
      await remove(tester);
      expect(find.textContaining('debug log'), findsNothing);
    });
  });
}
