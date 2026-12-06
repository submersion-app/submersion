import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_candidates.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_settings_providers.dart';

/// The sweep that keeps Apple Health in step with the log (issue #2931).
/// Null off iOS.
final healthExportSweepProvider = Provider<HealthExportSweep?>((ref) {
  final service = ref.watch(healthExportServiceProvider);
  final runner = ref.watch(healthExportRunnerProvider);
  if (service == null || runner == null) return null;
  return HealthExportSweep(
    service: service,
    runner: runner,
    records: ref.watch(healthExportRecordStoreProvider),
    loadCandidates: (diverId, since) => readHealthExportCandidates(
      DatabaseService.instance.database,
      diverId: diverId,
      since: since,
    ),
    loadSavedFacts: (ids) =>
        readDiveExportFactsFor(DatabaseService.instance.database, ids),
  );
});

/// One automatic sweep for the diver the switch is bound to, or only the
/// deletes while it is off. Quiet: what it does shows in Health.
///
/// Runs at once: every caller but a test goes through
/// `healthExportSchedulerProvider`, which keeps sweeps from overlapping.
Future<HealthExportSweepResult?> runHealthAutoExport(
  ProviderContainer container, {
  void Function(int done, int total)? onProgress,
}) => sweepHealthExport(container.read, onProgress: onProgress);

/// [runHealthAutoExport] for any reader of providers, a `Ref`'s included.
Future<HealthExportSweepResult?> sweepHealthExport(
  T Function<T>(ProviderListenable<T> provider) read, {
  void Function(int done, int total)? onProgress,
}) async {
  final sweep = read(healthExportSweepProvider);
  if (sweep == null) return null;
  final settings = read(healthSettingsProvider);
  return sweep.run(
    diverId: settings.exportDiverId,
    since: settings.exportSince,
    onProgress: onProgress,
  );
}
