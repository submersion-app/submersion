import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/log_environment.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/problem_report/data/debug_log/debug_log_builder.dart';
import 'package:submersion/features/problem_report/data/debug_log/logbook_names.dart';
import 'package:submersion/features/problem_report/data/debug_log/maintainer_log_keys.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_environment_loader.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/data/report_relay_config.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';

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

/// Whom a debug log is sealed for. Without anyone the app offers none.
final maintainerLogKeysProvider = Provider<List<String>>(
  (ref) => maintainerLogKeys,
);

/// Whether a report can take the debug log along. Not from the sample logbook:
/// [debugLogSnapshotProvider] cannot prepare one there.
final isLogOfferedProvider = Provider<bool>(
  (ref) =>
      ref.watch(maintainerLogKeysProvider).isNotEmpty &&
      !ref.watch(demoModeActiveProvider),
);

/// The debug log for the report in the preview: read once per visit, so that
/// the text shown is the text sent, also by a retry. It stays in memory only.
///
/// It fails when the log or the logbook's names cannot be read. There is then
/// no log to send, because nothing else can tell which names to mask. So it is
/// while the sample logbook is open: the log names what is in the diver's own.
final debugLogSnapshotProvider = FutureProvider<DebugLogSnapshot>((ref) async {
  DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.share);
  final lines = await ref.read(logFileServiceProvider).readLines();
  final environment = await LogEnvironment.capture();
  return buildDebugLogSnapshot(
    lines: lines,
    header: environment.toExportHeader(),
    names: await loadLogbookNames(DatabaseService.instance.database),
  );
}, retry: (_, _) => null);

extension ReadableLog on AsyncValue<DebugLogSnapshot> {
  /// The log of this visit. While it is read again, or when that failed,
  /// [value] is still that of the visit before.
  DebugLogSnapshot? get current => isLoading || hasError ? null : value;
}

final problemReportNotifierProvider =
    AsyncNotifierProvider<ProblemReportNotifier, ProblemReportState>(
      ProblemReportNotifier.new,
    );
