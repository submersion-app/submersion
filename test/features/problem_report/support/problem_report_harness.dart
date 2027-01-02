import 'dart:async';

import 'dart:io' show FileSystemException;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/pages/my_reports_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_preview_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/report_log_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import 'fake_report_relay.dart';

/// Keeps the data in memory: file access does not finish inside the fake
/// clock of a widget test.
class MemoryReportStore implements ProblemReportStore {
  MemoryReportStore({
    ProblemReportDraft? draft,
    List<SentReport> sent = const [],
    List<UnsettledReport> unsettled = const [],
  }) : data = ProblemReportData(
         installationId: 'install',
         draft: draft,
         sent: sent,
         unsettled: unsettled,
       );

  ProblemReportData data;
  int saves = 0;

  /// Makes every save fail.
  bool isDiskFull = false;

  @override
  Future<ProblemReportData> load() async => data;

  @override
  Future<void> save(ProblemReportData data) async {
    if (isDiskFull) throw const FileSystemException('No space left');
    saves++;
    this.data = data;
  }
}

SentReport sentReport(
  int number, {
  SentReportState state = SentReportState.open,
}) => SentReport(
  reportId: 'report-$number',
  token: 'token-$number',
  title: 'Report $number',
  issueNumber: number,
  issueUrl: Uri.parse(
    'https://github.com/submersion-app/submersion/issues/$number',
  ),
  sentAt: DateTime.utc(2026, 12, 22, 12),
  state: state,
);

/// Debug mode without preferences or a log file.
class FakeDebugMode extends StateNotifier<bool> implements DebugModeNotifier {
  FakeDebugMode(super.state);

  @override
  Future<void> enable() async => state = true;

  @override
  Future<void> disable() async => state = false;
}

Override fakeDebugMode({required bool isOn}) =>
    debugModeNotifierProvider.overrideWith((ref) => FakeDebugMode(isOn));

DebugLogSnapshot fakeLog([
  List<String> lines = const ['=== log ===', 'First line', 'Second LINE'],
]) => DebugLogSnapshot(
  text: lines.join('\n'),
  lineCount: lines.length - 1,
  bytes: 418000,
  first: DateTime(2026, 12, 28, 9, 14),
  last: DateTime(2026, 12, 30, 17, 2),
);

/// The report pages under a home page, as the router nests them.
class ProblemReportHarness {
  ProblemReportHarness({
    MemoryReportStore? store,
    FakeReportRelay? relay,
    this.logKeys = const [],
    this.isDebugMode = false,
    this.isDemo = false,
  }) : store = store ?? MemoryReportStore(),
       relay = relay ?? FakeReportRelay();

  final MemoryReportStore store;
  final FakeReportRelay relay;
  final opened = <Uri>[];

  /// Whom a log is sealed for. Without a key there is no log to offer.
  final List<String> logKeys;
  final bool isDebugMode;

  /// Whether the sample logbook is open.
  final bool isDemo;

  /// Answers each reading of the debug log.
  Future<DebugLogSnapshot> Function() readLog = () async => fakeLog();
  int logReads = 0;

  Future<bool> _launch(Uri uri) async {
    opened.add(uri);
    return true;
  }

  Future<void> pump(
    WidgetTester tester, {
    String path = ProblemReportPaths.form,
    Size size = const Size(400, 1600),
    double textScale = 1,
    Locale locale = const Locale('en'),
    bool byAddress = false,
  }) async {
    await pumpWithoutSettling(
      tester,
      byAddress: byAddress,
      path: path,
      size: size,
      textScale: textScale,
      locale: locale,
    );
    await tester.pumpAndSettle();
  }

  /// For a page that keeps showing progress. [byAddress] opens [path] as a
  /// browser does, with the pages it is nested in beneath it.
  Future<void> pumpWithoutSettling(
    WidgetTester tester, {
    required String path,
    Size size = const Size(400, 1600),
    double textScale = 1,
    Locale locale = const Locale('en'),
    bool byAddress = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
          routes: [
            GoRoute(
              path: 'report-problem',
              builder: (_, _) => ProblemReportPage(launch: _launch),
              routes: [
                GoRoute(
                  path: 'preview',
                  builder: (_, _) => ProblemReportPreviewPage(launch: _launch),
                  routes: [
                    GoRoute(
                      path: 'log',
                      builder: (_, _) => const ReportLogPage(),
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: 'my-reports',
              builder: (_, _) => MyReportsPage(launch: _launch),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: locale,
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          problemReportStoreProvider.overrideWithValue(store),
          reportRelayClientProvider.overrideWithValue(relay),
          reportEnvironmentProvider.overrideWith(
            (ref) async => fakeEnvironment,
          ),
          maintainerLogKeysProvider.overrideWithValue(logKeys),
          demoModeActiveProvider.overrideWithValue(isDemo),
          fakeDebugMode(isOn: isDebugMode),
          debugLogSnapshotProvider.overrideWith((ref) {
            logReads++;
            return readLog();
          }),
        ],
      ),
    );
    byAddress ? router.go(path) : unawaited(router.push(path));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  ProblemReportState state(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).last),
  ).read(problemReportNotifierProvider).requireValue;
}
