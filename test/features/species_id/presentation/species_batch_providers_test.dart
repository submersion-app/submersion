import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_resume_store.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../helpers/test_database.dart';
import '../domain/manifest_fixture.dart';

MediaItem _photo(String id, String diveId) => MediaItem(
  id: id,
  diveId: diveId,
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// The providers behind Find species over many dives (issue #5127).
void main() {
  final pack = InstalledPack(
    manifest: SpeciesPackManifest.parse(manifestJson()),
    directory: '/pack',
    detectorPaths: const ['/pack/detector.mlpackage'],
    classifierPath: '/pack/classifier.mlpackage',
  );

  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
  });

  group('speciesBatchAvailableProvider', () {
    Future<bool> available(InstalledPack? installed) async {
      final container = ProviderContainer(
        overrides: [
          installedSpeciesPackProvider.overrideWith((ref) async => installed),
        ],
      );
      addTearDown(container.dispose);
      container.listen(speciesBatchAvailableProvider, (_, _) {});
      await container.read(installedSpeciesPackProvider.future);
      return container.read(speciesBatchAvailableProvider);
    }

    test('offered with a pack installed', () async {
      expect(await available(pack), isTrue);
    });

    test('not offered without a pack', () async {
      expect(await available(null), isFalse);
    });

    test('not offered where the feature is off', () async {
      marineLifeIdEnabled = false;
      expect(await available(pack), isFalse);
    });
  });

  group('the batch and its progress', () {
    late Completer<void> gate;
    late List<String> operations;
    // What the next item asked comes to; one at a time.
    var nextOutcome = RunItemOutcome.done;
    late ProviderContainer container;
    late Directory dir;

    setUp(() async {
      await setUpTestDatabase();
      dir = await Directory.systemTemp.createTemp('species_batch_providers');
      gate = Completer<void>();
      operations = [];
      nextOutcome = RunItemOutcome.done;
      container = ProviderContainer(
        overrides: [
          speciesBatchResumeStoreProvider.overrideWithValue(
            SpeciesBatchResumeStore(() async => dir),
          ),
          speciesBatchDatabaseProvider.overrideWithValue(
            () async => '/logbook.db',
          ),
          speciesBatchDiverProvider.overrideWithValue(() async => 'me'),
          installedSpeciesPackProvider.overrideWith((ref) async => pack),
          diveSpeciesRunProvider.overrideWith(
            (ref) => DiveSpeciesRun(
              mediaForDive: (diveId) async => [_photo('p-$diveId', diveId)],
              diveLocation: (_) async =>
                  (exists: true, site: null, entry: null),
              request: (_, _) async {
                await gate.future;
                final outcome = nextOutcome;
                nextOutcome = RunItemOutcome.done;
                return outcome;
              },
              cancel: (_) {},
              applyAll: (_, _) async => 0,
              applyAllInto: (_, _, operationId) async {
                operations.add(operationId);
                return const {};
              },
              databaseGeneration: () => 0,
            ),
          ),
        ],
      );
      addTearDown(() async {
        if (!gate.isCompleted) gate.complete();
        await container.read(speciesBatchRunProvider.notifier).done;
        container.dispose();
        await tearDownTestDatabase();
        if (await dir.exists()) await dir.delete(recursive: true);
      });
    });

    /// Until the batch reached its first dive: it keeps its dives in a file
    /// before each, which takes more than one turn of the event loop.
    Future<void> untilRunning() async {
      for (var i = 0; i < 200; i++) {
        if (container.read(speciesBatchRunProvider)?.currentDiveId != null) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('no progress with no batch going', () {
      expect(container.read(speciesBatchProgressProvider), isNull);
    });

    test('a running batch folds in the dive in progress, and files under '
        'one fresh operation', () async {
      container.listen(speciesBatchProgressProvider, (_, _) {});
      final batch = container.read(speciesBatchRunProvider.notifier);
      batch.start(
        const SpeciesBatchPlan(
          dives: [
            PlannedDive(diveId: 'd1', items: 1, toLookAt: 1),
            PlannedDive(diveId: 'd2', items: 1, toLookAt: 1),
          ],
        ),
      );
      await untilRunning();

      final progress = container.read(speciesBatchProgressProvider)!;
      expect(progress.diveNumber, 1);
      expect(progress.diveCount, 2);
      expect(progress.itemsTotal, 2);

      gate.complete();
      await batch.done;
      expect(container.read(speciesBatchProgressProvider), isNull);
      // A new operation id, kept for both dives: nothing undid it.
      expect(operations, hasLength(2));
      expect(operations.toSet(), hasLength(1));
      expect(operations.first, isNotEmpty);
    });
    test('a running batch keeps its dives for a restart, and forgets them '
        'once it ends', () async {
      final batch = container.read(speciesBatchRunProvider.notifier);
      final store = container.read(speciesBatchResumeStoreProvider);
      batch.start(
        const SpeciesBatchPlan(
          dives: [
            PlannedDive(diveId: 'd1', items: 1, toLookAt: 1),
            PlannedDive(diveId: 'd2', items: 1, toLookAt: 1),
          ],
        ),
      );
      await untilRunning();

      final kept = (await store.read())!;
      expect(kept.dives.map((d) => d.diveId), ['d1', 'd2']);
      expect(kept.database, '/logbook.db');
      expect(kept.diverId, 'me');

      gate.complete();
      await batch.done;
      expect(await store.read(), isNull);
    });

    test('a running batch holds auto sync, but not while its dive waits for '
        'the device to cool down (issue #5406)', () async {
      final holds = container.read(autoSyncHoldsProvider);
      final batch = container.read(speciesBatchRunProvider.notifier);
      batch.start(
        const SpeciesBatchPlan(
          dives: [PlannedDive(diveId: 'd1', items: 1, toLookAt: 1)],
        ),
      );
      await untilRunning();
      expect(holds.isHeld, isTrue);

      nextOutcome = RunItemOutcome.tooHot;
      gate.complete();
      for (var i = 0; i < 200; i++) {
        final run = container.read(diveSpeciesRunProvider)['d1'];
        if (run?.pauseReason == DiveRunPause.tooHot) break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(
        container.read(diveSpeciesRunProvider)['d1']?.pauseReason,
        DiveRunPause.tooHot,
      );
      expect(holds.isHeld, isFalse);

      batch.resume();
      await batch.done;
      expect(holds.isHeld, isFalse);
    });

    test('at the start, a batch kept in this logbook carries on', () async {
      await container
          .read(speciesBatchResumeStoreProvider)
          .write(
            const SpeciesBatchResume(
              dives: [
                PlannedDive(diveId: 'd1', items: 1, toLookAt: 1),
                PlannedDive(diveId: 'd2', items: 1, toLookAt: 1),
                PlannedDive(diveId: 'd3', items: 1, toLookAt: 1),
              ],
              onDeviceOnly: false,
              fresh: false,
              database: '/logbook.db',
            ),
          );

      expect(await container.read(speciesBatchResumerProvider)(), 3);
      expect(container.read(speciesBatchRunProvider)!.diveCount, 3);
      gate.complete();
      await container.read(speciesBatchRunProvider.notifier).done;
    });
  });
}
