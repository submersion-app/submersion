import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

void main() {
  late Directory root;
  late FakeReportRelay relay;
  late ProviderContainer container;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('problem_report_notifier');
    addTearDown(() => root.deleteSync(recursive: true));
    relay = FakeReportRelay();
    container = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(
          ProblemReportStore(directory: root.path),
        ),
        reportRelayClientProvider.overrideWithValue(relay),
        reportEnvironmentProvider.overrideWith((ref) async => fakeEnvironment),
      ],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
  });

  ProblemReportNotifier notifier() =>
      container.read(problemReportNotifierProvider.notifier);
  ProblemReportState state() =>
      container.read(problemReportNotifierProvider).requireValue;
  Future<ProblemReportData> stored() =>
      ProblemReportStore(directory: root.path).load();

  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays blank.',
  );

  Future<void> failSend(RelayException error) async {
    relay.onSend = (_) => throw error;
    await notifier().send(const TargetUndecided());
  }

  test('saves an edit after a pause, and at once on flush', () async {
    notifier().edit(draft);
    expect((await stored()).draft, isNull);

    await notifier().flush();
    expect((await stored()).draft?.title, 'Chart is empty');

    notifier().edit(draft.copyWith(title: 'Later'));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect((await stored()).draft?.title, 'Later');
  });

  // A file that was only locked for a moment is moved aside by the first
  // save, so there must be none without a reason.
  test('saves nothing while nothing has changed', () async {
    final quiet = MemoryReportStore(draft: draft);
    final container = ProviderContainer(
      overrides: [problemReportStoreProvider.overrideWithValue(quiet)],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
    final notifier = container.read(problemReportNotifierProvider.notifier);

    await notifier.flush();
    notifier.startPreview();
    await notifier.flush();
    expect(quiet.saves, 0);

    notifier.edit(draft.copyWith(title: 'Changed'));
    await notifier.flush();
    await notifier.flush();
    expect(quiet.saves, 1);
  });

  test('tries again after a save that failed', () async {
    final full = MemoryReportStore()..isDiskFull = true;
    final container = ProviderContainer(
      overrides: [problemReportStoreProvider.overrideWithValue(full)],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
    final notifier = container.read(problemReportNotifierProvider.notifier)
      ..edit(draft);
    await notifier.flush();

    full.isDiskFull = false;
    await notifier.flush();

    expect(full.data.draft?.title, draft.title);
    expect(
      container.read(problemReportNotifierProvider).requireValue.saveFailed,
      isFalse,
    );
  });

  test('sends nothing that could not be saved first', () async {
    final full = MemoryReportStore()..isDiskFull = true;
    final container = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(full),
        reportRelayClientProvider.overrideWithValue(relay),
        reportEnvironmentProvider.overrideWith((ref) async => fakeEnvironment),
      ],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
    final notifier = container.read(problemReportNotifierProvider.notifier)
      ..edit(draft);
    ProblemReportState state() =>
        container.read(problemReportNotifierProvider).requireValue;

    await notifier.send(const TargetComment(12));

    expect(relay.sends, isEmpty);
    expect(state().phase, SendPhase.idle);
    expect(state().error?.error, RelayError.notSaved);
    expect(state().data.draft?.title, draft.title);
    expect(state().data.draft?.unconfirmed, isEmpty);

    full.isDiskFull = false;
    await notifier.send(state().target);

    expect(relay.sends, hasLength(1));
    expect(state().phase, SendPhase.published);
    expect(full.data.sent.single.token, draft.token);
  });

  test('text edited in a second tab stays when the first one sent', () async {
    notifier().edit(draft);
    await notifier().flush();
    final second = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(
          ProblemReportStore(directory: root.path),
        ),
        reportRelayClientProvider.overrideWithValue(relay),
        reportEnvironmentProvider.overrideWith((ref) async => fakeEnvironment),
      ],
    );
    addTearDown(second.dispose);
    await second.read(problemReportNotifierProvider.future);
    await notifier().send(const TargetUndecided());

    // The relay answers a known report ID with what it published before.
    relay.onSend = (_) async => fakePublished(6071, text: draft);
    final tab = second.read(problemReportNotifierProvider.notifier)
      ..edit(draft.copyWith(title: 'Edited in the second tab'));
    await tab.send(const TargetUndecided());

    final kept = second.read(problemReportNotifierProvider).requireValue;
    expect(kept.phase, SendPhase.published);
    expect(kept.data.draft?.title, 'Edited in the second tab');
    expect(kept.data.draft?.reportId, isNot(draft.reportId));
    final back = await stored();
    expect(back.sent.single.title, draft.title);
    expect(back.draft?.title, 'Edited in the second tab');
  });

  test('a discard also ends text that another tab gave a new ID', () async {
    notifier().edit(draft);
    await notifier().flush();
    final second = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(
          ProblemReportStore(directory: root.path),
        ),
      ],
    );
    addTearDown(second.dispose);
    await second.read(problemReportNotifierProvider.future);
    final tab = second.read(problemReportNotifierProvider.notifier)
      ..edit(draft.copyWith(title: 'Edited in the second tab'));
    await tab.flush();
    await notifier().send(const TargetUndecided());
    expect((await stored()).draft?.title, 'Edited in the second tab');

    expect(await tab.discard(), isTrue);

    final back = await stored();
    expect(back.draft, isNull);
    expect(back.sent.single.title, draft.title);
  });

  // The second tab's draft takes the only place there is while the first tab
  // sends, no answer arrives, and both tabs close.
  group('a send that lost its answer and its draft', () {
    late ProviderContainer reopened;

    ProviderContainer openTab() {
      final tab = ProviderContainer(
        overrides: [
          problemReportStoreProvider.overrideWithValue(
            ProblemReportStore(directory: root.path),
          ),
          reportRelayClientProvider.overrideWithValue(relay),
          reportEnvironmentProvider.overrideWith(
            (ref) async => fakeEnvironment,
          ),
        ],
      );
      addTearDown(tab.dispose);
      return tab;
    }

    setUp(() async {
      final second = openTab();
      await second.read(problemReportNotifierProvider.future);
      notifier().edit(draft);
      await notifier().flush();
      final other = second.read(problemReportNotifierProvider.notifier)
        ..edit(ProblemReportDraft.create().copyWith(title: 'Other draft'));
      await other.flush();
      await failSend(
        const RelayException(RelayError.offline, resultUnknown: true),
      );
      reopened = openTab();
      await reopened.read(problemReportNotifierProvider.future);
    });

    ProblemReportData data() =>
        reopened.read(problemReportNotifierProvider).requireValue.data;
    Future<bool> refresh() =>
        reopened.read(problemReportNotifierProvider.notifier).refreshStatuses();

    test('is listed once the relay says it is public', () async {
      relay
        ..found = fakePublished(6071, text: draft)
        ..states = {draft.token: SentReportState.open};

      expect(await refresh(), isTrue);

      final report = data().sent.single;
      expect(report.reportId, draft.reportId);
      expect(report.token, draft.token);
      expect(report.title, draft.title);
      expect(report.issueNumber, 6071);
      expect(report.state, SentReportState.open);
      final back = await stored();
      expect(back.sent.single.token, draft.token);
      expect(back.unsettled, isEmpty);
      expect(back.draft?.title, 'Other draft');
    });

    // The relay may still be publishing it.
    test('stays on record while the relay does not know it', () async {
      expect(await refresh(), isTrue);

      expect(data().sent, isEmpty);
      expect((await stored()).unsettled.single.token, draft.token);
    });

    test('stays on record while the relay cannot be asked', () async {
      relay.offline = true;

      expect(await refresh(), isFalse);

      expect((await stored()).unsettled.single.token, draft.token);
    });

    // Everyone behind one address shares the relay's daily requests.
    test('is asked about together with the sent reports', () async {
      final asked = <String>[];
      relay.onFind = () => asked.add('find');

      expect(await refresh(), isTrue);

      expect(relay.statusCalls, 1);
      expect(relay.statusTokens, [draft.token]);
      expect(asked, isEmpty);
    });

    test('can be removed', () async {
      final notifier = reopened.read(problemReportNotifierProvider.notifier);
      relay.offline = true;
      expect(await notifier.remove(draft.reportId), RemoveResult.relayFailed);
      expect(data().unsettled, hasLength(1));

      relay.offline = false;
      expect(await notifier.remove(draft.reportId), RemoveResult.removed);

      expect(relay.deleted, [draft.token]);
      expect(data().unsettled, isEmpty);
      final back = await stored();
      expect(back.unsettled, isEmpty);
      expect(back.draft?.title, 'Other draft');
    });
  });

  // Another tab sent the draft, and this one stored its copy again and was
  // then reloaded.
  test('a report that is already listed is not listed twice', () async {
    final listed = SentReport(
      reportId: draft.reportId,
      token: draft.token,
      title: draft.title,
      issueNumber: 6071,
      issueUrl: sentReport(6071).issueUrl,
      sentAt: DateTime.utc(2026, 12, 22, 12),
    );
    final stale = draft.copyWith(title: 'Edited since');
    final store = MemoryReportStore(draft: stale, sent: [listed]);
    final container = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(store),
        reportRelayClientProvider.overrideWithValue(relay),
        reportEnvironmentProvider.overrideWith((ref) async => fakeEnvironment),
      ],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
    relay.onSend = (_) async => fakePublished(6071);

    await container
        .read(problemReportNotifierProvider.notifier)
        .send(const TargetUndecided());

    final after = container.read(problemReportNotifierProvider).requireValue;
    expect(after.phase, SendPhase.published);
    expect(after.published?.title, listed.title);
    expect([for (final r in store.data.sent) r.title], [listed.title]);
    expect(store.data.draft?.title, 'Edited since');
    expect(store.data.draft?.reportId, isNot(listed.reportId));
  });

  test('discard forgets the draft for good', () async {
    notifier().edit(draft);
    await notifier().discard();

    expect(state().data.draft, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect((await stored()).draft, isNull);
  });

  group('with a full disk', () {
    late MemoryReportStore full;
    late ProviderContainer container;
    late ProblemReportNotifier notifier;

    Future<void> openWith({ProblemReportDraft? draft}) async {
      full = MemoryReportStore(draft: draft, sent: [sentReport(3)]);
      container = ProviderContainer(
        overrides: [
          problemReportStoreProvider.overrideWithValue(full),
          reportRelayClientProvider.overrideWithValue(relay),
        ],
      );
      addTearDown(container.dispose);
      await container.read(problemReportNotifierProvider.future);
      notifier = container.read(problemReportNotifierProvider.notifier);
      full.isDiskFull = true;
    }

    ProblemReportState state() =>
        container.read(problemReportNotifierProvider).requireValue;

    test('a stored draft stays until its removal is saved', () async {
      await openWith(draft: draft);

      expect(await notifier.discard(), isFalse);
      expect(state().data.draft?.title, draft.title);

      full.isDiskFull = false;
      expect(await notifier.discard(), isTrue);
      expect(state().data.draft, isNull);
      expect(full.data.draft, isNull);
    });

    // Nothing is stored that could come back.
    test('a draft that was never stored can be discarded', () async {
      await openWith();
      notifier.edit(draft);
      await notifier.flush();

      expect(await notifier.discard(), isTrue);

      expect(state().data.draft, isNull);
    });

    test('a sent report stays until its removal is saved', () async {
      await openWith();

      expect(await notifier.remove('report-3'), RemoveResult.notSaved);
      expect(state().data.sent, hasLength(1));

      full.isDiskFull = false;
      expect(await notifier.remove('report-3'), RemoveResult.removed);
      expect(state().data.sent, isEmpty);
      expect(full.data.sent, isEmpty);
    });
  });

  test('text typed while a removal is saved is kept', () async {
    notifier().edit(draft);
    await notifier().send(const TargetUndecided());
    final next = ProblemReportDraft.create().copyWith(title: 'Next');

    final removal = notifier().remove(draft.reportId);
    await Future<void>.delayed(Duration.zero);
    notifier().edit(next);
    await removal;
    await notifier().flush();

    expect(state().data.draft?.title, 'Next');
    final back = await stored();
    expect(back.draft?.title, 'Next');
    expect(back.sent, isEmpty);
  });

  test('a published report replaces the draft and comes first', () async {
    notifier().edit(draft);
    await notifier().send(const TargetUndecided());
    final second = ProblemReportDraft.create().copyWith(title: 'Second');
    notifier().edit(second);
    await notifier().send(const TargetUndecided());

    expect(state().phase, SendPhase.published);
    expect(state().published?.title, 'Second');
    expect(state().data.draft, isNull);
    final back = await stored();
    expect(back.draft, isNull);
    expect([for (final r in back.sent) r.title], ['Second', 'Chart is empty']);
  });

  for (final error in RelayError.values) {
    test('keeps the draft after ${error.name}', () async {
      notifier().edit(draft);
      await failSend(RelayException(error));

      expect(state().error?.error, error);
      expect(state().phase, isNot(SendPhase.sending));
      expect(state().data.draft?.title, 'Chart is empty');
      expect((await stored()).draft?.title, 'Chart is empty');
    });
  }

  test('two quick sends make one request', () async {
    notifier().edit(draft);

    await Future.wait([
      notifier().send(const TargetUndecided()),
      notifier().send(const TargetUndecided()),
    ]);

    expect(relay.sends, hasLength(1));
    expect(state().data.sent, hasLength(1));
  });

  test('stores that a send is under way before making it', () async {
    notifier().edit(draft);
    bool? unconfirmedDuringSend;
    relay.onSend = (_) async {
      unconfirmedDuringSend = (await stored()).draft?.unconfirmed.isNotEmpty;
      throw const RelayException(RelayError.rateLimited);
    };

    await notifier().send(const TargetUndecided());

    expect(unconfirmedDuringSend, isTrue);
    expect(state().data.draft?.unconfirmed, isEmpty);
  });

  group('after an answer was lost', () {
    setUp(() async {
      notifier().edit(draft);
      await failSend(
        const RelayException(RelayError.offline, resultUnknown: true),
      );
      expect(state().data.draft?.unconfirmed, isNotEmpty);
      relay
        ..onSend = null
        ..sends.clear();
      notifier().edit(state().data.draft!.copyWith(title: 'Edited since'));
    });

    test('a report that did arrive is not sent again', () async {
      notifier().edit(state().data.draft!.copyWith(title: draft.title));
      relay.found = fakePublished(6071, text: draft);

      await notifier().send(const TargetUndecided());

      expect(relay.sends, isEmpty);
      expect(state().phase, SendPhase.published);
      expect(state().data.sent.single.issueNumber, 6071);
      expect(state().data.draft, isNull);
    });

    void expectEditedTextKept({bool afterSending = true}) {
      if (afterSending) {
        expect(state().phase, SendPhase.published);
        expect(state().published?.title, 'Chart is empty');
      }
      expect(state().data.sent.single.title, 'Chart is empty');
      expect(state().data.sent.single.token, draft.token);
      final kept = state().data.draft!;
      expect(kept.title, 'Edited since');
      expect(kept.description, draft.description);
      expect(kept.unconfirmed, isEmpty);
      expect(kept.reportId, isNot(draft.reportId));
      expect(kept.token, isNot(draft.token));
    }

    test('text edited since stays when the first version arrived', () async {
      relay.found = fakePublished(6071, text: draft);

      await notifier().send(const TargetUndecided());

      expect(relay.sends, isEmpty);
      expectEditedTextKept();
      expect((await stored()).draft?.title, 'Edited since');
    });

    test('text edited since stays when the relay repeats its answer', () async {
      relay.onSend = (_) async => fakePublished(6071, text: draft);

      await notifier().send(const TargetUndecided());

      expectEditedTextKept();
    });

    test('a refused lookup leaves the question open', () async {
      relay.onFind = () => throw const RelayException(RelayError.rateLimited);

      await notifier().send(const TargetUndecided());

      expect(relay.sends, isEmpty);
      expect(state().data.draft?.unconfirmed.single.title, 'Chart is empty');
    });

    // The relay holds a repeated ID back for a minute, so the second answer
    // is easily lost too.
    test('a second lost answer does not hide which text is public', () async {
      await failSend(
        const RelayException(RelayError.githubUnavailable, resultUnknown: true),
      );
      expect(
        [for (final s in state().data.draft!.unconfirmed) s.title],
        ['Chart is empty', 'Edited since'],
      );
      relay
        ..onSend = null
        ..found = fakePublished(6071, text: draft);

      await notifier().send(const TargetUndecided());

      expectEditedTextKept();
    });

    test('the edited text is done once it is the public one', () async {
      await failSend(
        const RelayException(RelayError.githubUnavailable, resultUnknown: true),
      );
      relay.found = fakePublished(6071, text: state().data.draft);

      await notifier().send(const TargetUndecided());

      expect(state().published?.title, 'Edited since');
      expect(state().data.draft, isNull);
    });

    test('public text the app does not recognise costs no edit', () async {
      relay.found = fakePublished(6071);

      await notifier().send(const TargetUndecided());

      expectEditedTextKept();
    });

    // The relay limits and blocks before it looks at the report ID.
    test('a refusal says nothing about the earlier send', () async {
      await failSend(const RelayException(RelayError.rateLimited));
      expect(state().data.draft?.unconfirmed.single.title, 'Chart is empty');
      relay.onSend = (_) async => fakePublished(6071, text: draft);

      await notifier().send(const TargetUndecided());

      expectEditedTextKept();
    });

    group('My reports', () {
      setUp(() {
        relay
          ..found = fakePublished(6071, text: draft)
          ..states = {draft.token: SentReportState.closed};
      });

      test('finds the report without sending anything', () async {
        notifier().edit(state().data.draft!.copyWith(title: draft.title));

        expect(await notifier().refreshStatuses(), isTrue);

        expect(relay.sends, isEmpty);
        final report = state().data.sent.single;
        expect(report.issueNumber, 6071);
        expect(report.state, SentReportState.closed);
        expect(state().phase, SendPhase.idle);
        expect(state().error, isNull);
        expect(state().unanswered, isEmpty);
        final back = await stored();
        expect(back.draft, isNull);
        expect(back.sent.single.token, draft.token);
      });

      test('leaves text edited since as a report of its own', () async {
        expect(await notifier().refreshStatuses(), isTrue);

        expect(relay.sends, isEmpty);
        expectEditedTextKept(afterSending: false);
        expect((await stored()).draft?.title, 'Edited since');
      });

      test('keeps the draft as it is while nobody knows the report', () async {
        relay
          ..found = null
          ..states = {};

        expect(await notifier().refreshStatuses(), isTrue);

        expect(relay.statusTokens, [draft.token]);
        expect(state().data.sent, isEmpty);
        expect(state().data.draft?.title, 'Edited since');
        expect(state().unanswered.single.title, 'Chart is empty');
      });

      test('leaves a send on its way alone', () async {
        relay
          ..found = null
          ..onSend = (text) async {
            relay.statusTokens = const [];
            expect(state().unanswered, isEmpty);
            expect(await notifier().refreshStatuses(), isTrue);
            expect(relay.statusTokens, isEmpty);
            return fakePublished(6072, text: text);
          };

        await notifier().send(const TargetUndecided());

        expect(state().phase, SendPhase.published);
        expect(state().data.sent.single.issueNumber, 6072);
      });

      test('does not interfere with a send begun meanwhile', () async {
        final answer = Completer<SendResult>();
        relay
          ..found = null
          ..onSend = (_) => answer.future;
        late Future<void> send;
        relay.onStatus = () async {
          send = notifier().send(const TargetUndecided());
          await pumpEventQueue();
          relay.found = fakePublished(6071, text: draft);
        };

        expect(await notifier().refreshStatuses(), isTrue);
        expect(state().phase, SendPhase.sending);
        expect(state().data.sent, isEmpty);

        answer.complete(fakePublished(6071, text: draft));
        await send;
        expectEditedTextKept();
      });
    });

    test('a report that did not arrive is sent', () async {
      await notifier().send(const TargetUndecided());

      expect(relay.sends.single.title, 'Edited since');
    });

    test('nothing is sent while the first result stays unknown', () async {
      relay.onFind = () =>
          throw const RelayException(RelayError.offline, resultUnknown: true);

      await notifier().send(const TargetUndecided());

      expect(relay.sends, isEmpty);
      expect(state().error?.error, RelayError.offline);
      expect(state().data.draft?.unconfirmed, isNotEmpty);
    });
  });

  test('a report on its way cannot be discarded', () async {
    notifier().edit(draft);
    relay.onSend = (_) async {
      await notifier().discard();
      expect(state().phase, SendPhase.sending);
      expect(state().data.draft?.title, 'Chart is empty');
      return fakePublished(6071, text: draft);
    };

    await notifier().send(const TargetUndecided());

    expect(state().phase, SendPhase.published);
    expect(state().data.sent.single.title, 'Chart is empty');
  });

  test('an unforeseen failure ends the send and keeps the draft', () async {
    notifier().edit(draft);
    relay.onSend = (_) => throw StateError('unforeseen');

    await notifier().send(const TargetUndecided());

    expect(state().phase, SendPhase.idle);
    expect(state().error?.error, RelayError.unexpected);
    expect(state().data.draft?.unconfirmed, isNotEmpty);
  });

  test('a new visit to the preview starts without an old error', () async {
    notifier().edit(draft);
    await failSend(const RelayException(RelayError.offline));

    notifier().startPreview();

    expect(state().error, isNull);
    expect(state().data.draft?.title, 'Chart is empty');
  });

  group('similar issues', () {
    setUp(() async {
      notifier().edit(draft);
      relay.onSend = (_) async =>
          SendNeedsChoice([fakeSimilar(1), fakeSimilar(2)]);
      await notifier().send(const TargetUndecided());
    });

    test('are offered without publishing', () {
      expect(state().phase, SendPhase.choosing);
      expect([for (final i in state().similar) i.number], [1, 2]);
      expect(state().data.sent, isEmpty);
      expect(state().data.draft?.unconfirmed, isEmpty);
    });

    test('drop one that was closed in the meantime', () async {
      relay.onSend = (_) => throw const RelayException(RelayError.targetClosed);
      await notifier().send(const TargetComment(1));

      expect(state().phase, SendPhase.choosing);
      expect([for (final i in state().similar) i.number], [2]);
      expect(state().error?.error, RelayError.targetClosed);
    });

    test('stay on offer when the choice could not be sent', () async {
      await failSend(const RelayException(RelayError.rateLimited));

      expect(state().phase, SendPhase.choosing);
      expect(state().similar, hasLength(2));
    });

    test('are forgotten when the text changes', () {
      notifier().edit(draft.copyWith(title: 'Something else'));

      expect(state().phase, SendPhase.idle);
      expect(state().similar, isEmpty);
    });
  });

  group('sent reports', () {
    late SentReport report;
    setUp(() async {
      notifier().edit(draft);
      await notifier().send(const TargetUndecided());
      report = state().data.sent.single;
    });

    test('take the state the relay gives', () async {
      relay.states = {report.token: SentReportState.closed};

      expect(await notifier().refreshStatuses(), isTrue);

      expect(state().data.sent.single.state, SentReportState.closed);
      expect((await stored()).sent.single.state, SentReportState.closed);
    });

    test('keep their last state when the relay cannot be asked', () async {
      relay.offline = true;
      expect(await notifier().refreshStatuses(), isFalse);
      expect(state().data.sent.single.state, SentReportState.open);
    });

    // The relay deletes its record 30 days after the issue is closed.
    test('count as closed once the relay no longer knows them', () async {
      expect(await notifier().refreshStatuses(), isTrue);

      expect(state().data.sent.single.state, SentReportState.closed);
      expect((await stored()).sent.single.state, SentReportState.closed);
    });

    test('stay open when sent while the others are checked', () async {
      relay
        ..states = {report.token: SentReportState.open}
        ..onStatus = () async {
          notifier().edit(ProblemReportDraft.create().copyWith(title: 'New'));
          await notifier().send(const TargetUndecided());
        };

      expect(await notifier().refreshStatuses(), isTrue);

      expect(
        [for (final r in state().data.sent) (r.title, r.state)],
        [
          ('New', SentReportState.open),
          ('Chart is empty', SentReportState.open),
        ],
      );
    });

    test('go only after the relay has forgotten them', () async {
      relay.offline = true;
      expect(
        await notifier().remove(report.reportId),
        RemoveResult.relayFailed,
      );
      expect(state().data.sent, hasLength(1));

      relay.offline = false;
      expect(await notifier().remove(report.reportId), RemoveResult.removed);
      expect(relay.deleted, [report.token]);
      expect((await stored()).sent, isEmpty);
    });
  });
}
