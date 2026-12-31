import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';

/// What the action that reports a problem is called: the form once the relay
/// is live, GitHub's issue list until then.
String watchReportProblemLabel(BuildContext context, WidgetRef ref) =>
    ref.watch(reportRelayUriProvider) == null
    ? context.l10n.settings_about_reportIssue
    : context.l10n.problemReport_title;

/// Opens the report form, or GitHub's issue list while the relay is not live.
void openProblemReport(
  BuildContext context,
  WidgetRef ref, {
  UrlLaunch launch = openInBrowser,
}) => unawaited(
  ref.read(reportRelayUriProvider) == null
      ? launchReportIssue(context, launch: launch)
      : context.push(ProblemReportPaths.form),
);
