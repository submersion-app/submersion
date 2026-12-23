import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_environment_loader.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/data/report_relay_config.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';

/// Address of the relay, or null while it is not live. Null hides the form:
/// one that cannot send must not be offered.
final reportRelayUriProvider = Provider<Uri?>(
  (ref) => reportRelayUrl.isEmpty ? null : Uri.parse(reportRelayUrl),
);

final problemReportStoreProvider = Provider<ProblemReportStore>(
  (ref) => ProblemReportStore(
    keepOutOfBackup: ref.read(deviceStorageServiceProvider).excludeFromBackup,
  ),
);

/// Read only once a report is being sent or looked up, which cannot happen
/// while [reportRelayUriProvider] is null.
final reportRelayClientProvider = Provider<ReportRelayClient>((ref) {
  final base = ref.watch(reportRelayUriProvider);
  if (base == null) throw StateError('The report relay has no address');
  final client = createPlatformHttpClient();
  ref.onDispose(client.close);
  return ReportRelayClient(base, client);
});

/// The build and system named in reports. One value for the preview and the
/// send, so what is sent is what was shown.
final reportEnvironmentProvider = FutureProvider<ReportEnvironment>(
  (ref) => loadReportEnvironment(),
);

final problemReportNotifierProvider =
    AsyncNotifierProvider<ProblemReportNotifier, ProblemReportState>(
      ProblemReportNotifier.new,
    );
