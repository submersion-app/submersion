import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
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

/// Whether the service hands the engine the pack's people detector (issue
/// #5887): only with the diver detection flag on.
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late FakeEngine engine;
  late MediaIdentificationService service;
  var ids = 0;

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_people');
    engine = FakeEngine();
    ids = 0;
    service = MediaIdentificationService(
      engine: engine,
      loadPack: () async => pack(people: true),
      identifications: MediaIdentificationRepository(database: library),
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      resolveImage: (item) async =>
          IdentificationImage.path('/photos/${item.id}.jpeg'),
      taggedSpecies: (_) async => const [],
      enabled: () => true,
      databaseGeneration: () => 0,
      now: () => DateTime.utc(2026, 12, 18),
      newId: () => 'id-${ids++}',
      idleUnload: const Duration(minutes: 5),
    );
    addTearDown(resetDiverDetectionEnabled);
  });
  tearDown(() async {
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  test('with the flag off the service loads no people detector', () async {
    diverDetectionEnabled = false;

    await service.request(photo('m1'));

    expect(engine.loads.single.peopleDetector, isNull);
  });

  test('with the flag on it loads the pack\'s', () async {
    diverDetectionEnabled = true;

    await service.request(photo('m1'));

    final people = engine.loads.single.peopleDetector!;
    expect(
      people.detector.path,
      '/pack/2026.11.1/detector-people/detector-people.mlpackage',
    );
    expect(people.classIndex, 1);
  });

  test('turning the flag on loads the models again', () async {
    diverDetectionEnabled = false;
    await service.request(photo('m1'));
    diverDetectionEnabled = true;

    await service.request(photo('m2'));

    expect(engine.loads.map((m) => m.peopleDetector != null), [false, true]);
  });
}
