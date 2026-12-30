import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/presentation/pages/my_reports_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/problem_report_preview_page.dart';
import 'package:submersion/features/problem_report/presentation/pages/report_log_page.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

/// The report pages (#5979). They belong on the root navigator, outside the
/// app shell: the planning notice opens the form from a dialog there, and a
/// page inside the shell would open underneath it.
List<RouteBase> problemReportRoutes() => [
  GoRoute(
    path: ProblemReportPaths.form,
    name: 'problemReport',
    redirect: _toSettingsWithoutRelay,
    builder: (context, state) => const ProblemReportPage(),
    routes: [
      GoRoute(
        path: ProblemReportPaths.previewSegment,
        name: 'problemReportPreview',
        builder: (context, state) => const ProblemReportPreviewPage(),
        routes: [
          GoRoute(
            path: ProblemReportPaths.logSegment,
            name: 'problemReportLog',
            builder: (context, state) => const ReportLogPage(),
          ),
        ],
      ),
    ],
  ),
  GoRoute(
    path: ProblemReportPaths.myReports,
    name: 'myReports',
    redirect: _toSettingsWithoutRelay,
    builder: (context, state) => const MyReportsPage(),
  ),
];

/// An address typed in a browser must not reach a form that cannot send.
String? _toSettingsWithoutRelay(BuildContext context, GoRouterState state) =>
    ProviderScope.containerOf(
          context,
          listen: false,
        ).read(reportRelayUriProvider) ==
        null
    ? '/settings'
    : null;
