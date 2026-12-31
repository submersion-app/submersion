import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

import '../../support/fake_report_relay.dart';
import '../../support/open_sealed_log.dart';
import '../../support/problem_report_harness.dart';

/// Sending the debug log with a report.
void main() {
  const offline = RelayException(RelayError.offline, resultUnknown: true);

  late TestLogKey key;
  late FakeReportRelay relay;
  late MemoryReportStore store;

  /// How often the log was read, which each text names.
  late int reads;
  late Future<DebugLogSnapshot> Function() readLog;

  final draft = ProblemReportDraft.create().copyWith(
    title: 'Chart is empty',
    description: 'It stays blank.',
    includeLog: true,
  );

  setUpAll(() async => key = await newTestLogKey());
  setUp(() {
    relay = FakeReportRelay();
    store = MemoryReportStore(draft: draft);
    reads = 0;
    readLog = () async =>
        DebugLogSnapshot(text: 'log ${++reads}', lineCount: 1, bytes: 5);
  });

  Future<ProviderContainer> open({
    List<String>? keys,
    bool isDemo = false,
  }) async {
    final container = ProviderContainer(
      overrides: [
        problemReportStoreProvider.overrideWithValue(store),
        reportRelayClientProvider.overrideWithValue(relay),
        reportEnvironmentProvider.overrideWith((ref) async => fakeEnvironment),
        maintainerLogKeysProvider.overrideWithValue(keys ?? [key.public]),
        demoModeActiveProvider.overrideWithValue(isDemo),
        debugLogSnapshotProvider.overrideWith((ref) => readLog()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(problemReportNotifierProvider.future);
    return container;
  }

  ProblemReportNotifier notifier(ProviderContainer container) =>
      container.read(problemReportNotifierProvider.notifier);
  ProblemReportState state(ProviderContainer container) =>
      container.read(problemReportNotifierProvider).requireValue;
  Future<List<String?>> sentLogs() async => [
    for (final log in relay.logs)
      log == null
          ? null
          : await openSealedLog(log, reportId: draft.reportId, key: key),
  ];

  test('the text shown is the text the maintainers read', () async {
    final container = await open();
    notifier(container).startPreview();
    final shown = await container.read(debugLogSnapshotProvider.future);

    await notifier(container).send(const TargetUndecided());

    expect(await sentLogs(), [shown.text]);
    expect(state(container).published?.hasLog, isTrue);
    expect(state(container).logNotSent, isFalse);
    expect(store.data.sent.single.hasLog, isTrue);
  });

  group('sends no log', () {
    Future<void> expectNone({List<String>? keys, bool isDemo = false}) async {
      final container = await open(keys: keys, isDemo: isDemo);
      await notifier(container).send(const TargetUndecided());
      expect(relay.logs, [null]);
      expect(state(container).published?.hasLog, isFalse);
      expect(state(container).logNotSent, isFalse);
    }

    test('unless the diver switched it on', () async {
      store = MemoryReportStore(draft: draft.copyWith(includeLog: false));
      await expectNone();
    });

    test('with a change request', () async {
      store = MemoryReportStore(draft: draft.copyWith(kind: ReportKind.change));
      await expectNone();
    });

    test('while the app has no key', () async {
      await expectNone(keys: const []);
    });

    test('while the sample logbook is open', () async {
      await expectNone(isDemo: true);
      expect(reads, 0);
    });

    test('when it is empty', () async {
      readLog = () async =>
          const DebugLogSnapshot(text: 'header', lineCount: 0, bytes: 6);
      await expectNone();
    });

    test('when it could not be prepared', () async {
      readLog = () async => throw StateError('locked');
      await expectNone();
    });
  });

  test('a retry and a choice send the text already shown', () async {
    final container = await open();
    relay.onSend = (_) => throw offline;
    await notifier(container).send(const TargetUndecided());
    relay.onSend = (_) async => SendNeedsChoice([fakeSimilar(12)]);
    await notifier(container).send(const TargetUndecided());
    relay.onSend = null;
    await notifier(container).send(const TargetNewIssue());

    expect(await sentLogs(), ['log 1', 'log 1', 'log 1']);
    expect(state(container).phase, SendPhase.published);
  });

  // The maintainers have the log for 90 days from then, not from the day the
  // diver looks at My reports.
  test('a report found later is listed with the time it was sent', () async {
    final container = await open();
    relay.onSend = (text) {
      relay
        ..found = fakePublished(12, text: text, hasLog: true)
        ..states = {draft.token: SentReportState.open};
      throw offline;
    };
    await notifier(container).send(const TargetUndecided());
    final noted = store.data.draft!.unconfirmed.single;
    expect(DateTime.now().difference(noted.sentAt!).inMinutes, 0);

    final sentAt = DateTime.now().toUtc().subtract(const Duration(days: 100));
    store = MemoryReportStore(
      draft: draft.withUnconfirmed([
        (
          title: noted.title,
          fingerprint: noted.fingerprint,
          textHash: noted.textHash,
          hasLog: noted.hasLog,
          sentAt: sentAt,
        ),
      ]),
    );
    final later = await open();
    expect(await notifier(later).refreshStatuses(), isTrue);

    final report = store.data.sent.single;
    expect(report.sentAt, sentAt);
    expect(report.hasLog, isTrue);
    expect(report.isLogStored(DateTime.now()), isFalse);
  });

  test('a new visit to the preview reads the log again', () async {
    final container = await open();
    relay.onSend = (_) => throw const RelayException(RelayError.rateLimited);
    await notifier(container).send(const TargetUndecided());
    notifier(container).startPreview();
    await notifier(container).send(const TargetUndecided());

    expect(await sentLogs(), ['log 1', 'log 2']);
  });

  test('a refused log leaves the report to go without it', () async {
    final container = await open();
    relay.onSend = (_) => throw const RelayException(RelayError.logRefused);
    await notifier(container).send(const TargetComment(12));
    expect(state(container).error?.error, RelayError.logRefused);
    expect(state(container).data.draft?.unconfirmed, isEmpty);

    relay.onSend = null;
    await notifier(container).sendWithoutLog();

    expect(await sentLogs(), ['log 1', null]);
    expect(relay.targets.last, isA<TargetComment>());
    expect(state(container).published?.hasLog, isFalse);
    expect(state(container).logNotSent, isFalse);
  });

  test(
    'a log that cannot be sealed was not sent, nor was the report',
    () async {
      final container = await open(keys: ['not a key']);
      await notifier(container).send(const TargetUndecided());

      expect(relay.sends, isEmpty);
      expect(state(container).error?.error, RelayError.logRefused);
      expect(state(container).error?.resultUnknown, isFalse);
      expect(state(container).data.draft?.unconfirmed, isEmpty);
      expect(store.data.draft?.unconfirmed, isEmpty);
      expect(state(container).unanswered, isEmpty);
    },
  );

  test('a retry after that leaves the log out as well', () async {
    final container = await open();
    relay.onSend = (_) => throw offline;
    await notifier(container).send(const TargetUndecided());
    await notifier(container).sendWithoutLog();
    await notifier(container).send(state(container).target);

    expect(await sentLogs(), ['log 1', null, null]);
    expect(store.data.draft?.includeLog, isFalse);
  });

  group('after an answer was lost', () {
    test('switching the log on publishes nothing twice', () async {
      store = MemoryReportStore(draft: draft.copyWith(includeLog: false));
      final container = await open();
      relay.onSend = (_) => throw offline;
      await notifier(container).send(const TargetUndecided());
      relay.found = fakePublished(6071, text: draft);
      notifier(container)
        ..edit(state(container).data.draft!.copyWith(includeLog: true))
        ..startPreview();
      await notifier(container).send(const TargetUndecided());

      expect(relay.logs, [null]);
      expect(state(container).published?.hasLog, isFalse);
      expect(state(container).logNotSent, isTrue);
      expect(state(container).data.draft, isNull);
    });

    test('switching it off does not hide the log that arrived', () async {
      final container = await open();
      relay.onSend = (_) => throw offline;
      await notifier(container).send(const TargetUndecided());
      relay.found = fakePublished(6071, text: draft, hasLog: true);
      await notifier(container).sendWithoutLog();

      expect(relay.logs, hasLength(1));
      expect(state(container).published?.hasLog, isTrue);
      expect(state(container).logNotSent, isFalse);
      expect(state(container).data.draft, isNull);
    });
  });
}
