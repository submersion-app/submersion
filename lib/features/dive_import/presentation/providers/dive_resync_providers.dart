import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/data/services/dive_resync_orchestrator.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/services/default_tank_preset_resolver.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';

/// Shared [ImportedFileRepository]; overridable so tests can point it at their
/// own database.
final importedFileRepositoryProvider = Provider<ImportedFileRepository>(
  (ref) => ImportedFileRepository(),
);

/// The [DiveReimportService] a resync writes through.
///
/// Watches the surfacing-pressure setting so a resync run after the diver
/// flips it applies the current preference, as the import does (issue
/// #5519).
final diveReimportServiceProvider = Provider<DiveReimportService>(
  (ref) => DiveReimportService(
    db: DatabaseService.instance.database,
    trimTankPressureAtSurfacing: ref.watch(
      settingsProvider.select((s) => s.trimTankPressureAtSurfacing),
    ),
    tankDefaultsLoader: () => loadResyncTankDefaults(ref),
  ),
);

/// The tank defaults the file import fills cylinders from, read as the
/// import wizard reads them for the active diver, whose dive a resync runs
/// on: null when the diver has not opted in to applying them to imports.
@visibleForTesting
Future<ResyncTankDefaults?> loadResyncTankDefaults(Ref ref) async {
  final settings = ref.read(settingsProvider);
  if (!settings.applyDefaultTankToImports) return null;
  final preset =
      await DefaultTankPresetResolver(
        repository: ref.read(tankPresetRepositoryProvider),
      ).resolve(
        settings.defaultTankPreset,
        diverId: await ref.read(validatedCurrentDiverIdProvider.future),
      );
  return (preset: preset, startPressure: settings.defaultStartPressure);
}

/// Provider for the [DiveResyncOrchestrator] singleton.
final diveResyncOrchestratorProvider = Provider<DiveResyncOrchestrator>((ref) {
  final db = DatabaseService.instance.database;
  return DiveResyncOrchestrator(
    db: db,
    importedFiles: ref.watch(importedFileRepositoryProvider),
    writer: ref.watch(diveReimportServiceProvider),
  );
});

/// Whether [diveId] has a stored original file it can be resynced from, still
/// held HERE.
///
/// `imported_file_id` syncs as part of its dive, while the row it names is a
/// top-level entity with its own clock and its own place in the changeset, so
/// a device can legitimately hold the reference without holding the bytes --
/// the file row has not arrived yet, or the peer that wrote the reference is
/// below the schema floor. Gating on the reference alone would offer the
/// action there, so the row lookup is part of the answer.
///
/// A Shearwater Cloud database counts only where its dive logs can be
/// decoded, which a browser cannot do (issue #4165).
final diveHasImportedFileProvider = FutureProvider.family<bool, String>((
  ref,
  diveId,
) async {
  final importedFiles = ref.watch(importedFileRepositoryProvider);
  ref.invalidateSelfWhen(
    ref.watch(diveRepositoryProvider).watchDiveDetailChanges(),
  );
  // The detail tick covers `dive_data_sources` but not `imported_files`, and
  // the two arrive independently: a sync that applies the reference first
  // leaves this provider holding a false nothing would ever recompute.
  ref.invalidateSelfWhen(importedFiles.watchImportedFilesChanges());
  final decodesDiveLogs = ref.watch(
    deviceCapabilitiesProvider.select((caps) => caps.diveComputerDownload),
  );
  final db = DatabaseService.instance.database;
  final source =
      await (db.select(db.diveDataSources)
            ..where((t) => t.diveId.equals(diveId))
            ..where((t) => t.isPrimary.equals(true))
            ..limit(1))
          .getSingleOrNull();
  final storedFileId = source?.importedFileId;
  if (storedFileId == null) return false;
  if (!decodesDiveLogs &&
      source!.sourceFileFormat == ImportFormat.shearwaterDb.name) {
    return false;
  }
  return importedFiles.exists(storedFileId);
});
