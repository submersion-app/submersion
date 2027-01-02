import 'package:flutter/widgets.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_exporter.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/data/services/healthkit_export_service.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Saving dives to Apple Health (issue #2931): iOS and iPadOS only, like the
/// import. Null elsewhere.
final healthExportServiceProvider = Provider<HealthExportService?>((ref) {
  if (!HostPlatform.isIOS) return null;
  return HealthKitExportService();
});

/// Whether Submersion may save active energy to Apple Health. It is asked for
/// with the workouts, but a diver can refuse it alone, and one who turned
/// saving on before energy was saved was never asked.
// no-tick: a HealthKit permission, not a query result. Read again after each
// request for it, and when the app comes back to the front: one refused
// earlier can only be given in the Settings app.
final healthExportEnergyAllowedProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final service = ref.watch(healthExportServiceProvider);
  if (service == null) return false;
  final backInFront = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(backInFront.dispose);
  return service.canSaveEnergy();
});

// no-tick: the records are device preferences, read when asked for.
final healthExportRecordStoreProvider = Provider<HealthExportRecordStore>(
  (ref) => HealthExportRecordStore(ref.watch(sharedPreferencesProvider)),
);

final healthExportRunnerProvider = Provider<HealthExportRunner?>((ref) {
  final service = ref.watch(healthExportServiceProvider);
  if (service == null) return null;
  final dives = ref.watch(diveRepositoryProvider);
  return HealthExportRunner(
    service: service,
    energy: DiveEnergyExporter(DiveEnergyRepository()),
    records: ref.watch(healthExportRecordStoreProvider),
    loadDive: dives.getDiveById,
    loadFacts: (id) =>
        readDiveExportFacts(DatabaseService.instance.database, id),
    diverExists: (id) async =>
        await ref.read(diverRepositoryProvider).getDiverById(id) != null,
  );
});
