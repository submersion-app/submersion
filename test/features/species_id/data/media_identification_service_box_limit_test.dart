import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// The diver's limit on the animals one photo or video frame yields: the
/// models are loaded with it, and loaded again when it changes.
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late FakeEngine engine;
  late MediaIdentificationService service;
  int? limit;
  var ids = 0;

  MediaIdentificationService build({bool withLimit = true}) =>
      MediaIdentificationService(
        engine: engine,
        loadPack: () async => pack(),
        identifications: MediaIdentificationRepository(database: library),
        embeddings: IdentificationEmbeddingRepository(database: local),
        crops: IdentificationCropStore(supportPath: () async => support.path),
        resolveImage: (item) async =>
            IdentificationImage.path('/photos/${item.id}.jpeg'),
        taggedSpecies: (_) async => const [],
        enabled: () => true,
        databaseGeneration: () => 0,
        now: () => DateTime.utc(2026, 11, 29),
        newId: () => 'id-${ids++}',
        idleUnload: const Duration(minutes: 5),
        boxLimit: withLimit ? () => limit : null,
      );

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_limit');
    engine = FakeEngine();
    limit = null;
    ids = 0;
    service = build();
  });
  tearDown(() async {
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  test('with no limit set, the pack\'s own is loaded', () async {
    await service.request(photo('m1'));

    final loaded = engine.loads.single;
    expect(loaded.maxBoxes, 8);
    expect(loaded.detectors.single.maxBoxes, 8);
  });

  test('a service given no limit loads the pack\'s own', () async {
    await service.dispose();
    service = build(withLimit: false);

    await service.request(photo('m1'));

    expect(engine.loads.single.maxBoxes, 8);
  });

  test('the limit set is loaded, for the merge and the detector', () async {
    limit = 16;

    await service.request(photo('m1'));

    final loaded = engine.loads.single;
    expect(loaded.maxBoxes, 16);
    expect(loaded.detectors.single.maxBoxes, 16);
  });

  test('an unchanged limit loads the models once', () async {
    limit = 16;

    await service.request(photo('m1'));
    await service.request(photo('m2'));

    expect(engine.loads, hasLength(1));
    expect(engine.analysed, hasLength(2));
  });

  test(
    'a changed limit loads the models again before the next photo',
    () async {
      await service.request(photo('m1'));
      limit = 24;

      await service.request(photo('m2'));

      expect(engine.loads.map((m) => m.maxBoxes), [8, 24]);
      expect(engine.loads.last.detectors.single.maxBoxes, 24);
      // The second photo was analysed after the new limit was loaded.
      expect(engine.events.lastIndexOf('load'), greaterThan(0));
      expect(
        engine.events.indexOf('analyze:/photos/m2.jpeg'),
        greaterThan(engine.events.lastIndexOf('load')),
      );
    },
  );

  test('going back to the pack\'s own loads it again', () async {
    limit = 4;
    await service.request(photo('m1'));
    limit = null;

    await service.request(photo('m2'));

    expect(engine.loads.map((m) => m.maxBoxes), [4, 8]);
  });

  group(
    'two services on one engine (the app\'s and the Identify viewer\'s)',
    () {
      test('a load by the other with another limit is loaded over', () async {
        final viewer = build();
        addTearDown(viewer.dispose);
        await service.request(photo('m1'));
        limit = 16;
        await viewer.request(photo('m2'));
        limit = null;

        await service.request(photo('m3'));

        expect(engine.loads.map((m) => m.maxBoxes), [8, 16, 8]);
        expect(
          engine.events.indexOf('analyze:/photos/m3.jpeg'),
          greaterThan(engine.events.lastIndexOf('load')),
        );
      });

      test('a load by the other with the same limit is not repeated', () async {
        final viewer = build();
        addTearDown(viewer.dispose);
        await service.request(photo('m1'));
        await viewer.request(photo('m2'));

        await service.request(photo('m3'));

        expect(engine.loads.map((m) => m.maxBoxes), [8, 8]);
      });

      test('models the other unloaded are loaded again before the next '
          'photo is tried', () async {
        final viewer = build();
        await service.request(photo('m1'));
        await viewer.request(photo('m2'));
        await viewer.dispose();

        await service.request(photo('m3'));

        // Loaded first, so the photo never meets an empty engine.
        expect(
          engine.events.where((e) => e == 'analyze:/photos/m3.jpeg'),
          hasLength(1),
        );
        expect(engine.loads, hasLength(3));
      });
    },
  );

  test(
    'a photo already analysed is not analysed again for a new limit',
    () async {
      await service.request(photo('m1'));
      limit = 32;

      await service.request(photo('m1'));

      expect(engine.analysed, hasLength(1));
    },
  );

  test('Analyse again (a fresh request) detects it again with the new '
      'limit', () async {
    await service.request(photo('m1'));
    limit = 24;

    await service.request(photo('m1'), fresh: true);

    expect(engine.analysed, hasLength(2));
    expect(engine.loads.map((m) => m.maxBoxes), [8, 24]);
    expect(
      engine.events.lastIndexOf('analyze:/photos/m1.jpeg'),
      greaterThan(engine.events.lastIndexOf('load')),
    );
  });
}
