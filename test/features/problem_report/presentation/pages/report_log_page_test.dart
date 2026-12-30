import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/report_log_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_log_switch.dart';

import '../../../../helpers/test_app.dart';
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
  }) => ProblemReportHarness(
    store: MemoryReportStore(draft: draft),
    logKeys: logKeys,
    isDebugMode: isDebugMode,
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('the switch', () {
    final off = draft.copyWith(includeLog: false);
    final theSwitch = find.byType(SwitchListTile);

    testWidgets('is hidden while nobody could read a log', (tester) async {
      await harnessFor(off, logKeys: const []).pump(tester);
      expect(theSwitch, findsNothing);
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

    final without = <String, Future<DebugLogSnapshot> Function()>{
      'debug log is empty': () async =>
          const DebugLogSnapshot(text: 'h', lineCount: 0, bytes: 1),
      'could not be prepared': () async => throw StateError('locked'),
    };
    for (final MapEntry(key: reason, value: readLog) in without.entries) {
      testWidgets('a log that $reason holds nothing up', (tester) async {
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

    testWidgets('a log that may have arrived can be removed too', (
      tester,
    ) async {
      await ProblemReportHarness(
        store: MemoryReportStore(
          unsettled: const [
            UnsettledReport(
              reportId: 'r',
              token: 't',
              sends: [
                (title: 'Lost', fingerprint: 'a', textHash: 'b', hasLog: true),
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
    });
  });
}
