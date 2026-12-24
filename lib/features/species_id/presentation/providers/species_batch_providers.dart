import 'dart:io';

import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/platform/app_directories.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/repositories/dive_media_batch_repository.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_planner.dart';
import 'package:submersion/features/species_id/data/services/species_batch_resume_store.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/data/services/species_new_media.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// The media of many dives at once (issue #5127).
final diveMediaBatchRepositoryProvider = Provider<DiveMediaBatchRepository>(
  (ref) => DiveMediaBatchRepository(),
);

/// Counts what Find species over many dives will do (issue #5127).
final speciesBatchPlannerProvider = Provider<SpeciesBatchPlanner>((ref) {
  final media = ref.watch(diveMediaBatchRepositoryProvider);
  return SpeciesBatchPlanner(
    mediaForDives: media.mediaForDives,
    placesOf: ref.read(divePlaceRepositoryProvider).placesOf,
    upToDate: (items, locationOf) async {
      final installed = await ref.read(installedSpeciesPackProvider.future);
      if (installed == null) return const {};
      return ref
          .read(mediaIdentificationServiceProvider)
          .upToDate(
            items,
            manifest: installed.manifest,
            locationOf: locationOf,
          );
    },
    withOpenSuggestions: (ids) async =>
        (await ref
                .read(mediaIdentificationRepositoryProvider)
                .mediaIdsWithSuggestions(among: ids))
            .toSet(),
    canApply: () => ref.read(autoApplierProvider).isOn,
    libraryOriginalHere: ref.read(libraryOriginalHereProvider),
    cachedHere: ref.read(mediaCachedHereProvider),
    diversNeeded: (items) =>
        ref.read(mediaIdentificationServiceProvider).diversNeeded(items),
  );
});

/// The logbook open now, which a kept batch belongs to: its path relative to
/// the app's support folder ([speciesBatchLogbookKey]).
final speciesBatchDatabaseProvider = Provider<Future<String> Function()>(
  (ref) =>
      () async => speciesBatchLogbookKey(
        await DatabaseService.instance.databasePath,
        supportDir: await AppDirectories.support(),
      ),
);

/// The diver active now, whose batch a kept one must be to carry on.
final speciesBatchDiverProvider = Provider<Future<String?> Function()>(
  (ref) =>
      () => ref.read(validatedCurrentDiverIdProvider.future),
);

/// Keeps the dives of a batch not finished yet, to carry on after the app
/// was closed (issue #5127).
final speciesBatchResumeStoreProvider = Provider<SpeciesBatchResumeStore>(
  (ref) => SpeciesBatchResumeStore(
    () async => Directory(await AppDirectories.support()),
  ),
);

/// Find species over many dives (issue #5127). Lives for the app session,
/// like the dives' own run, so leaving the page does not stop it.
final speciesBatchRunProvider =
    StateNotifierProvider<SpeciesBatchRun, SpeciesBatchRunState?>((ref) {
      final batch = SpeciesBatchRun(
        runs: () => ref.read(diveSpeciesRunProvider.notifier),
        databaseGeneration: () => DatabaseService.instance.generation,
        isReverted: (operationId) async {
          final db = DatabaseService.instance.databaseOrNull;
          // No logbook to read: unknown, so never added to.
          if (db == null) return true;
          final row = await (db.select(
            db.changeLogOperations,
          )..where((o) => o.id.equals(operationId))).getSingleOrNull();
          return row?.revertedById != null;
        },
        newOperationId: () => const Uuid().v4(),
        remember: (remaining) => ref
            .read(speciesBatchResumeStoreProvider)
            .remember(
              remaining,
              database: ref.read(speciesBatchDatabaseProvider),
              diverId: ref.read(speciesBatchDiverProvider),
            ),
      );
      // Auto sync waits while the batch runs (issue #5406): it writes rows
      // for every photo, and a sync after each of them kept the device
      // syncing for the whole run. Held across its dives, not only per dive,
      // but not while its dive waits for the device to cool down.
      final hold = AutoSyncHoldSwitch(ref.read(autoSyncHoldsProvider));
      SpeciesBatchRunState? batchState;
      void holdWhileWriting() {
        final current = batchState?.currentDiveId;
        // Only a pause for heat lets go: a dive's run ending between two
        // dives must not, or the hold's interval would start over each time.
        final cooling =
            current != null &&
            ref.read(diveSpeciesRunProvider)[current]?.pauseReason ==
                DiveRunPause.tooHot;
        hold.set((batchState?.isActive ?? false) && !cooling);
      }

      ref.listen(diveSpeciesRunProvider, (_, _) => holdWhileWriting());
      final removeListener = batch.addListener((state) {
        batchState = state;
        holdWhileWriting();
      });
      ref.onDispose(() {
        removeListener();
        hold.dispose();
      });
      return batch;
    });

/// Carries on a batch the app was closed in, at its start (issue #5127):
/// how many dives it carries on with, or null when nothing was resumed.
final speciesBatchResumerProvider = Provider<Future<int?> Function()>(
  (ref) => () async {
    // First what a run the app was closed in downloaded only to look: the
    // run carried on would see it as the diver's own copy and keep it.
    await ref.read(clearLeftoverSpeciesDownloadProvider)();
    return resumeSpeciesBatch(
      store: ref.read(speciesBatchResumeStoreProvider),
      batch: ref.read(speciesBatchRunProvider.notifier),
      database: ref.read(speciesBatchDatabaseProvider),
      diverId: ref.read(speciesBatchDiverProvider),
      available: () async =>
          marineLifeIdEnabled &&
          await ref.read(installedSpeciesPackProvider.future) != null,
    );
  },
);

/// The progress line of the batch running now, or null with none.
final speciesBatchProgressProvider = Provider<SpeciesBatchProgress?>((ref) {
  final batch = ref.watch(speciesBatchRunProvider);
  if (batch == null || !batch.isActive) return null;
  final current = batch.currentDiveId;
  final run = current == null
      ? null
      : ref.watch(diveSpeciesRunProvider.select((runs) => runs[current]));
  return SpeciesBatchProgress.of(batch, run);
});

/// Whether Find species over many dives is offered here: the feature is
/// on, this device can run the models and a pack is installed.
final speciesBatchAvailableProvider = Provider<bool>((ref) {
  if (!marineLifeIdEnabled) return false;
  return ref.watch(installedSpeciesPackProvider).value != null;
});

/// The moment from which media counts as new for Home's hint (issue #5127).
final speciesNewMediaMarkProvider = Provider<SpeciesNewMediaMark>(
  (ref) => SpeciesNewMediaMark(ref.watch(sharedPreferencesProvider)),
);

/// Photos and videos added since Home last offered them and not yet checked
/// for species (issue #5127), or null: none, no model here, or a run over
/// many dives going, which looks at them anyway. Home only offers them; it
/// never starts a run.
final speciesNewMediaProvider = FutureProvider.autoDispose<SpeciesNewMedia?>((
  ref,
) async {
  if (!ref.watch(speciesBatchAvailableProvider)) return null;
  final running = ref.watch(
    speciesBatchRunProvider.select((s) => s?.isActive ?? false),
  );
  if (running) return null;
  ref.invalidateSelfWhen(ref.read(mediaRepositoryProvider).watchMediaChanges());
  // A dive's own run looks at some of them meanwhile: counted again once it
  // has been quiet a moment, not after every photo it writes.
  ref.invalidateSelfWhen(
    ref
        .read(mediaIdentificationRepositoryProvider)
        .watchChanges()
        .debounce(kSpeciesNewMediaQuiet),
  );
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return null;
  final media = ref.read(diveMediaBatchRepositoryProvider);
  return findNewMedia(
    mark: ref.read(speciesNewMediaMarkProvider),
    diveIdsAddedAfter: (after) =>
        media.diveIdsWithMedia(diverId: diverId, addedAfter: after),
    // What is to look at, without asking the photo library where each
    // original is: the confirmation asks that once Find species is tapped.
    plan: (ids, after) => ref
        .read(speciesBatchPlannerProvider)
        // Home offers new media, not divers to find in old (issue #5887).
        .plan(
          ids,
          countNotOnDevice: false,
          addedAfter: after,
          withDivers: false,
        ),
  );
});

/// How long analyses must have stopped before Home counts its hint again.
const kSpeciesNewMediaQuiet = Duration(seconds: 2);
