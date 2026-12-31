import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_preview_page.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';

import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

void main() {
  Finder field(String label) => find.widgetWithText(TextField, label);

  ProblemReportNotifier notifierOf(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(ProblemReportPage)),
      ).read(problemReportNotifierProvider.notifier);

  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays blank.',
    steps: ['Import', 'Open the dive'],
    expected: 'A chart',
    githubUsername: 'octo-cat',
  );

  testWidgets('fills in a stored draft', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    ).pump(tester);

    for (final text in [
      'Chart is empty',
      'It stays blank.',
      'Import',
      'Open the dive',
      'A chart',
      'octo-cat',
      'Draft saved on this device',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('says what is missing and stays on the form', (tester) async {
    await ProblemReportHarness().pump(tester);

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(find.text('Fill in this field'), findsNWidgets(2));
    expect(find.byType(ProblemReportPreviewPage), findsNothing);

    await tester.enterText(field('Title'), 'Chart is empty');
    await tester.pumpAndSettle();
    expect(find.text('Fill in this field'), findsOneWidget);
  });

  testWidgets('opens the preview once the form is complete', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);

    await tester.enterText(field('Title'), 'Chart is empty');
    await tester.enterText(field('What happened'), 'It stays blank.');
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemReportPreviewPage), findsOneWidget);
    expect(harness.store.data.draft?.title, 'Chart is empty');
    expect(harness.relay.sends, isEmpty);
  });

  testWidgets('a change request hides the bug fields but keeps their text', (
    tester,
  ) async {
    await ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    ).pump(tester);

    await tester.tap(find.text('Change request'));
    await tester.pumpAndSettle();
    expect(find.text('What would you like'), findsOneWidget);
    expect(find.text('Steps to reproduce'), findsNothing);
    expect(find.text('A chart'), findsNothing);

    await tester.tap(find.text('Bug'));
    await tester.pumpAndSettle();
    expect(find.text('Open the dive'), findsOneWidget);
    expect(find.text('A chart'), findsOneWidget);
  });

  testWidgets('keeps the expected behavior and the user name', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);

    await tester.enterText(field('What did you expect'), 'A chart');
    await tester.enterText(field('GitHub username (optional)'), 'octo-cat');

    final kept = harness.state(tester).data.draft;
    expect(kept?.expected, 'A chart');
    expect(kept?.githubUsername, 'octo-cat');
  });

  testWidgets('names the limit of each text that is too long', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(
          title: 'x' * 121,
          description: 'x' * 10001,
          steps: ['x' * 501],
          expected: 'x' * 2001,
        ),
      ),
    ).pump(tester, size: const Size(400, 200000));

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    for (final limit in [120, 10000, 500, 2000]) {
      expect(
        find.text('Too long. The limit is $limit characters.'),
        findsOneWidget,
        reason: '$limit',
      );
    }
    expect(find.byType(ProblemReportPreviewPage), findsNothing);
  });

  testWidgets('steps can be added and removed', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    );
    await harness.pump(tester);

    await tester.tap(find.text('Add step'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Step 3'), 'Look');
    await tester.tap(find.byTooltip('Remove step 1'));
    await tester.pumpAndSettle();

    expect(harness.state(tester).data.draft?.steps, ['Open the dive', 'Look']);
    expect(field('Step 3'), findsNothing);
  });

  testWidgets('offers no more than 20 steps', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(steps: [for (var i = 0; i < 20; i++) 'Do $i']),
      ),
    ).pump(tester, size: const Size(400, 3000));

    expect(field('Step 20'), findsOneWidget);
    expect(find.text('Add step'), findsNothing);
  });

  testWidgets('goes to the topmost field with an error', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(title: '', steps: List.filled(10, 'Look')),
      ),
    ).pump(tester, size: const Size(390, 800));

    await tester.scrollUntilVisible(
      find.text('Preview'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(find.text('Fill in this field').hitTestable(), findsOneWidget);
    expect(
      tester.widget<TextField>(field('Title')).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('goes to the step that is too long', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(
          steps: [for (var i = 0; i < 20; i++) i == 14 ? 'x' * 501 : 'Look'],
        ),
      ),
    ).pump(tester, size: const Size(390, 800));

    await tester.scrollUntilVisible(
      find.text('Preview'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(field('Step 15')).focusNode!.hasFocus,
      isTrue,
    );
    expect(field('Step 15').hitTestable(), findsOneWidget);
  });

  testWidgets('two quick taps open one preview', (tester) async {
    await ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    ).pump(tester);

    await tester.tap(find.text('Preview'));
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemReportPreviewPage), findsNothing);
  });

  // A browser's Back button can leave the form open under a finished send.
  testWidgets('starts a new report once this one is published', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    );
    await harness.pump(tester);
    final router = GoRouter.of(tester.element(find.byType(ProblemReportPage)));
    final form = router.routerDelegate.currentConfiguration;
    await notifierOf(tester).send(const TargetUndecided());
    await tester.pumpAndSettle();
    router.restore(form);
    await tester.pumpAndSettle();

    expect(find.text('Chart is empty'), findsNothing);
    expect(find.text('Open the dive'), findsNothing);
    await tester.enterText(field('Title'), 'Second problem');
    await tester.pumpAndSettle();
    expect(harness.state(tester).data.draft?.reportId, isNot(draft.reportId));
    expect(harness.state(tester).data.draft?.description, isEmpty);
  });

  testWidgets('warns before discarding a report that may be public', (
    tester,
  ) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.withUnconfirmed([
          (
            title: 'Sent',
            fingerprint: 'abc',
            textHash: 'def',
            hasLog: false,
            sentAt: null,
          ),
        ]),
      ),
    ).pump(tester);

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard draft'));
    await tester.pumpAndSettle();

    expect(find.textContaining('may already be public'), findsOneWidget);
  });

  testWidgets('warns the same way right after a lost answer', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    );
    await harness.pump(tester);
    harness.relay.offline = true;
    await notifierOf(tester).send(const TargetUndecided());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard draft'));
    await tester.pumpAndSettle();

    expect(find.textContaining('may already be public'), findsOneWidget);
  });

  // A browser's Back button can leave the form open under a running send.
  testWidgets('offers no Discard while the report is sent', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    );
    await harness.pump(tester);
    final answer = Completer<SendResult>();
    harness.relay.onSend = (_) => answer.future;
    unawaited(notifierOf(tester).send(const TargetUndecided()));
    await tester.pump();

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open GitHub instead'), findsOneWidget);
    expect(find.text('Discard draft'), findsNothing);

    answer.completeError(const RelayException(RelayError.rateLimited));
    await tester.pumpAndSettle();
  });

  // Back in a browser restores the address without popping the preview.
  testWidgets('opens the preview again after a browser went back', (
    tester,
  ) async {
    await ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    ).pump(tester);
    final router = GoRouter.of(tester.element(find.byType(ProblemReportPage)));
    final form = router.routerDelegate.currentConfiguration;
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    router.restore(form);
    await tester.pumpAndSettle();
    expect(find.byType(ProblemReportPreviewPage), findsNothing);

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemReportPreviewPage), findsOneWidget);
  });

  // Back in a browser uncovers the form while the report is on its way.
  group('after a browser went back during a send the form shows', () {
    Future<ProblemReportHarness> send(
      WidgetTester tester,
      Future<SendResult> answer,
    ) async {
      final harness = ProblemReportHarness(
        store: MemoryReportStore(draft: draft),
      );
      await harness.pump(tester);
      harness.relay.onSend = (_) => answer;
      final router = GoRouter.of(
        tester.element(find.byType(ProblemReportPage)),
      );
      final form = router.routerDelegate.currentConfiguration;
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Send report'));
      await tester.pump();
      router.restore(form);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ProblemReportPreviewPage), findsNothing);
      return harness;
    }

    testWidgets('that it is on its way, and stays', (tester) async {
      final answer = Completer<SendResult>();
      await send(tester, answer.future);
      expect(find.text('Sending report').hitTestable(), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ProblemReportPage), findsOneWidget);

      answer.completeError(const RelayException(RelayError.rateLimited));
      await tester.pumpAndSettle();
      expect(find.textContaining('Too many reports'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Sending report'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a Retry that keeps to the chosen issue', (tester) async {
      final similar = Completer<SendResult>();
      final harness = await send(tester, similar.future);
      final router = GoRouter.of(
        tester.element(find.byType(ProblemReportPage)),
      );
      final form = router.routerDelegate.currentConfiguration;
      similar.complete(SendNeedsChoice([fakeSimilar(12)]));
      await tester.pumpAndSettle();
      final answer = Completer<SendResult>();
      harness.relay.onSend = (_) => answer.future;
      await tester.tap(find.text('This is my problem'));
      await tester.pump();
      router.restore(form);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      answer.completeError(
        const RelayException(RelayError.offline, resultUnknown: true),
      );
      await tester.pumpAndSettle();
      harness.relay.onSend = null;

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect((harness.relay.targets.last as TargetComment).issueNumber, 12);
      expect(find.text('Report sent'), findsOneWidget);
    });

    testWidgets('that it was published', (tester) async {
      final answer = Completer<SendResult>();
      await send(tester, answer.future);
      answer.complete(fakePublished(6071, text: draft));
      await tester.pumpAndSettle();

      expect(find.text('Report sent'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('that it failed', (tester) async {
      final answer = Completer<SendResult>();
      await send(tester, answer.future);
      answer.completeError(const RelayException(RelayError.rateLimited));
      await tester.pumpAndSettle();

      expect(find.textContaining('Too many reports'), findsOneWidget);
    });

    testWidgets('the similar issues', (tester) async {
      final answer = Completer<SendResult>();
      await send(tester, answer.future);
      answer.complete(SendNeedsChoice([fakeSimilar(1)]));
      await tester.pumpAndSettle();

      expect(find.textContaining('Similar issue 1'), findsOneWidget);
    });
  });

  testWidgets('claims no saved draft while saving fails', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);
    harness.store.isDiskFull = true;
    await tester.enterText(field('Title'), 'Disk is full');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Draft saved on this device'), findsNothing);

    await tester.enterText(field('Title'), 'Disk is still full');
    await tester.pump();
    expect(find.text('Draft saved on this device'), findsNothing);

    harness.store.isDiskFull = false;
    await tester.enterText(field('Title'), 'Disk has room');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Draft saved on this device'), findsOneWidget);
    expect(harness.store.data.draft?.title, 'Disk has room');
  });

  testWidgets('discards only after asking', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft),
    );
    await harness.pump(tester);

    Future<void> choose(String answer) async {
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard draft'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this draft?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, answer));
      await tester.pumpAndSettle();
    }

    await choose('Cancel');
    expect(harness.store.data.draft, isNotNull);
    expect(find.text('Chart is empty'), findsOneWidget);

    await choose('Discard draft');
    expect(harness.store.data.draft, isNull);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('stays open when the discard could not be saved', (tester) async {
    final harness = ProblemReportHarness(
      store: MemoryReportStore(draft: draft)..isDiskFull = true,
    );
    await harness.pump(tester);
    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Discard draft'));
    await tester.pumpAndSettle();

    expect(find.text('Chart is empty'), findsOneWidget);
    expect(find.textContaining('Free up some storage'), findsOneWidget);

    harness.store.isDiskFull = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(harness.store.data.draft, isNull);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('leaving the page saves at once', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);
    await tester.enterText(field('Title'), 'Half a title');

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(harness.store.data.draft?.title, 'Half a title');
  });

  testWidgets('going to the background saves at once', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);
    await tester.enterText(field('Title'), 'Half a title');
    expect(harness.store.data.draft, isNull);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    expect(harness.store.data.draft?.title, 'Half a title');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  });

  testWidgets('offers GitHub instead', (tester) async {
    final harness = ProblemReportHarness();
    await harness.pump(tester);

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open GitHub instead'));
    await tester.pumpAndSettle();

    expect(harness.opened.single.toString(), reportIssueUrl);
  });

  testWidgets('fits a narrow phone with large text and many steps', (
    tester,
  ) async {
    await ProblemReportHarness(
      store: MemoryReportStore(
        draft: draft.copyWith(
          title: 'x' * 300,
          steps: [for (var i = 0; i < 20; i++) 'Do this ' * 20],
        ),
      ),
    ).pump(
      tester,
      size: const Size(320, 9000),
      textScale: 2,
      locale: const Locale('de'),
    );

    await tester.tap(find.text('Vorschau'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Zu lang. Erlaubt sind 120 Zeichen.'), findsOneWidget);
  });
}
