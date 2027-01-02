import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_disclaimer_gate.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/presentation/pages/my_reports_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_preview_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/report_log_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_routes.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_problem_tiles.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../support/fake_report_relay.dart';
import '../../support/problem_report_harness.dart';

void main() {
  final opened = <Uri>[];
  setUp(opened.clear);

  /// Pumps [home] above the app's own report routes.
  Future<GoRouter> pump(
    WidgetTester tester, {
    MemoryReportStore? store,
    bool relayIsLive = true,
    Widget? home,
  }) async {
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(const AppSettings()),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body:
                home ??
                ReportProblemTiles(
                  launch: (uri) async {
                    opened.add(uri);
                    return true;
                  },
                ),
          ),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('Settings page')),
        ),
        ...problemReportRoutes(),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...base.cast(),
          reportRelayUriProvider.overrideWithValue(
            relayIsLive ? Uri.parse('https://relay.test') : null,
          ),
          problemReportStoreProvider.overrideWithValue(
            store ?? MemoryReportStore(),
          ),
          reportRelayClientProvider.overrideWithValue(FakeReportRelay()),
          reportEnvironmentProvider.overrideWith(
            (ref) async => fakeEnvironment,
          ),
          maintainerLogKeysProvider.overrideWithValue(const ['a key']),
          fakeDebugMode(isOn: false),
          debugLogSnapshotProvider.overrideWith((ref) async => fakeLog()),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  final draft = ProblemReportDraft.create().copyWith(title: 'Half a title');

  testWidgets('without a relay the row opens GitHub as before', (tester) async {
    await pump(
      tester,
      relayIsLive: false,
      store: MemoryReportStore(draft: draft, sent: [sentReport(3)]),
    );

    expect(find.text('Report a problem'), findsNothing);
    expect(find.text('Draft saved'), findsNothing);
    expect(find.text('My reports'), findsNothing);
    await tester.tap(find.text('Report an Issue'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), reportIssueUrl);
  });

  testWidgets('with a relay the row opens the form', (tester) async {
    await pump(tester);

    expect(find.text('Report an Issue'), findsNothing);
    expect(find.text('Draft saved'), findsNothing);
    expect(find.text('My reports'), findsNothing);
    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();
    expect(find.byType(ProblemReportPage), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('the preview opens the log to read', (tester) async {
    final router = await pump(
      tester,
      store: MemoryReportStore(
        draft: draft.copyWith(description: 'It stays blank.', includeLog: true),
      ),
    );
    router.go(ProblemReportPaths.preview);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Read the log'));
    await tester.tap(find.text('Read the log'));
    await tester.pumpAndSettle();

    expect(find.byType(ReportLogPage), findsOneWidget);
    expect(find.text('First line'), findsOneWidget);
  });

  testWidgets('says that a draft is waiting', (tester) async {
    await pump(tester, store: MemoryReportStore(draft: draft));
    expect(find.text('Draft saved'), findsOneWidget);
  });

  testWidgets('says nothing about a draft that could not be saved', (
    tester,
  ) async {
    await pump(tester, store: MemoryReportStore()..isDiskFull = true);
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ReportProblemTiles)),
    ).read(problemReportNotifierProvider.notifier);
    notifier.edit(draft);
    await notifier.flush();
    await tester.pumpAndSettle();

    expect(find.text('Draft saved'), findsNothing);
  });

  testWidgets('says nothing about an empty draft', (tester) async {
    await pump(
      tester,
      store: MemoryReportStore(draft: ProblemReportDraft.create()),
    );
    expect(find.text('Draft saved'), findsNothing);
  });

  testWidgets('My reports appears once a report was sent', (tester) async {
    await pump(tester, store: MemoryReportStore(sent: [sentReport(3)]));

    await tester.tap(find.text('My reports'));
    await tester.pumpAndSettle();
    expect(find.byType(MyReportsPage), findsOneWidget);
  });

  // Opening the page is what finds out whether it is public.
  testWidgets('My reports appears for a send that is still unsettled', (
    tester,
  ) async {
    await pump(
      tester,
      store: MemoryReportStore(
        unsettled: const [
          UnsettledReport(
            reportId: 'report',
            token: 'token',
            sends: [
              (
                title: 'Lost',
                fingerprint: 'a',
                textHash: 'b',
                hasLog: false,
                sentAt: null,
              ),
            ],
          ),
        ],
      ),
    );

    expect(find.text('My reports'), findsOneWidget);
  });

  testWidgets('My reports appears for a draft whose send got no answer', (
    tester,
  ) async {
    await pump(
      tester,
      store: MemoryReportStore(
        draft: draft.withUnconfirmed(const [
          (
            title: 'Lost',
            fingerprint: 'a',
            textHash: 'b',
            hasLog: false,
            sentAt: null,
          ),
        ]),
      ),
    );

    expect(find.text('Draft saved'), findsOneWidget);
    expect(find.text('My reports'), findsOneWidget);
  });

  testWidgets('the report addresses lead to Settings without a relay', (
    tester,
  ) async {
    final router = await pump(tester, relayIsLive: false);

    for (final path in [
      ProblemReportPaths.form,
      ProblemReportPaths.preview,
      ProblemReportPaths.myReports,
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.text('Settings page'), findsOneWidget, reason: path);
    }
  });

  testWidgets('sending through the app routes ends where it began', (
    tester,
  ) async {
    await pump(
      tester,
      store: MemoryReportStore(
        draft: draft.copyWith(description: 'It stays blank.'),
      ),
    );
    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.byType(ProblemReportPreviewPage), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemReportPage), findsNothing);
    expect(find.byType(ReportProblemTiles), findsOneWidget);
    expect(find.text('My reports'), findsOneWidget);
  });

  // The notice sits on the root navigator, so a page inside the shell would
  // open underneath it, out of reach.
  testWidgets('the form opens above the planning notice and returns to it', (
    tester,
  ) async {
    await pump(
      tester,
      home: const PlanningDisclaimerGate(child: Text('planning tools')),
    );
    expect(find.text('Planning Tools Disclaimer'), findsOneWidget);

    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();
    expect(find.text('Preview').hitTestable(), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(
      find.text('Planning Tools Disclaimer').hitTestable(),
      findsOneWidget,
    );
  });
}
