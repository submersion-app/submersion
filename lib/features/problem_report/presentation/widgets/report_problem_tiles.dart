import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/presentation/open_problem_report.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';

/// The rows in Settings, About, that report a problem and list earlier ones.
class ReportProblemTiles extends ConsumerWidget {
  const ReportProblemTiles({super.key, this.launch = openInBrowser});

  /// Opens links; replaced in tests.
  final UrlLaunch launch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(reportRelayUriProvider) == null
        ? null
        : ref.watch(problemReportNotifierProvider).value;
    final data = state?.data;
    final hasDraft =
        !(data?.draft?.isEmpty ?? true) && !(state?.saveFailed ?? false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.bug_report),
          title: Text(watchReportProblemLabel(context, ref)),
          subtitle: hasDraft ? Text(l10n.problemReport_draftExists) : null,
          onTap: () => openProblemReport(context, ref, launch: launch),
        ),
        // The page looks up what became of the unsettled ones.
        if (data != null &&
            (data.sent.isNotEmpty || data.unsettled.isNotEmpty)) ...[
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: Text(l10n.problemReport_myReports),
            onTap: () => unawaited(context.push(ProblemReportPaths.myReports)),
          ),
        ],
      ],
    );
  }
}
