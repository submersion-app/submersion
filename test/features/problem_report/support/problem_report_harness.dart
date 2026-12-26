import 'dart:io' show FileSystemException;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/pages/my_reports_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_preview_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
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

/// The report pages under a home page, as the router nests them.
class ProblemReportHarness {
  ProblemReportHarness({MemoryReportStore? store, FakeReportRelay? relay})
    : store = store ?? MemoryReportStore(),
      relay = relay ?? FakeReportRelay();

  final MemoryReportStore store;
  final FakeReportRelay relay;
  final opened = <Uri>[];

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
        ],
      ),
    );
    router.push(path);
    await tester.pumpAndSettle();
  }

  ProblemReportState state(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).last),
  ).read(problemReportNotifierProvider).requireValue;
}
