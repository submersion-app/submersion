import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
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
    late ProviderContainer container;
    late SharedPreferences prefs;

    setUp(() async {
      await setUpTestDatabase();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      gate = Completer<void>();
      operations = [];
      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          speciesBatchDatabaseProvider.overrideWithValue(
            () async => '/logbook.db',
          ),
          installedSpeciesPackProvider.overrideWith((ref) async => pack),
          diveSpeciesRunProvider.overrideWith(
            (ref) => DiveSpeciesRun(
              mediaForDive: (diveId) async => [_photo('p-$diveId', diveId)],
              diveLocation: (_) async =>
                  (exists: true, site: null, entry: null),
              request: (_, _) async {
                await gate.future;
                return RunItemOutcome.done;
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
        container.dispose();
        await tearDownTestDatabase();
      });
    });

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
      await pumpEventQueue();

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
      await pumpEventQueue();

      final kept = store.read()!;
      expect(kept.dives.map((d) => d.diveId), ['d1', 'd2']);
      expect(kept.database, '/logbook.db');

      gate.complete();
      await batch.done;
      expect(store.read(), isNull);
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
