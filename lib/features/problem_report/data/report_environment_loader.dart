import 'package:submersion/core/services/log_environment.dart';
import 'package:submersion/core/utils/browser_name.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';

/// Longest value the relay accepts for any of the three fields.
const _maxLength = 100;

/// The build and system to name in a report.
Future<ReportEnvironment> loadReportEnvironment() async =>
    reportEnvironmentFrom(await LogEnvironment.capture());

/// [loadReportEnvironment] for an environment already captured. A browser is
/// named by brand and version only, because the raw user agent becomes public.
ReportEnvironment reportEnvironmentFrom(LogEnvironment env) =>
    ReportEnvironment(
      appVersion: _cut(env.appVersion),
      platform: _cut(env.platform),
      osVersion: _cut(
        env.platform == 'web'
            ? browserNameAndVersion(env.osVersion)
            : env.osVersion,
      ),
    );

String _cut(String text) => String.fromCharCodes(text.runes.take(_maxLength));
