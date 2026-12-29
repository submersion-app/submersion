import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

const _diver = DetectedBox(
  box: IdentificationBox(x: 0.2, y: 0.1, width: 0.2, height: 0.6),
  score: 0.8,
);

/// A cache that cannot take a diver check (a failed write).
class _UnwritableDivers extends DiverMarkRepository {
  _UnwritableDivers(LocalCacheDatabase database) : super(database: database);

  @override
  Future<void> store(
    String mediaId,
    String peopleDetectorId,
    List<DetectedBox> marks,
  ) async => throw StateError('the cache cannot be written');
}

/// Photos checked for divers without being scanned for fish again (issue
/// #5887).
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late FakeEngine engine;
  late DiverMarkRepository divers;
  late MediaIdentificationRepository identifications;
  late MediaIdentificationService service;
  late LoadedPack installed;
  var generation = 0;
  var ids = 0;
  final reconciled = <String>[];

  MediaIdentificationService serviceWith(DiverMarkRepository checks) =>
      MediaIdentificationService(
        engine: engine,
        loadPack: () async => installed,
        identifications: identifications,
        embeddings: IdentificationEmbeddingRepository(database: local),
        crops: IdentificationCropStore(supportPath: () async => support.path),
        divers: checks,
        resolveImage: (item) async =>
            IdentificationImage.path('/photos/${item.id}.jpeg'),
        taggedSpecies: (id) async {
          reconciled.add(id);
          return const [];
        },
        enabled: () => true,
        databaseGeneration: () => generation,
        now: () => DateTime.utc(2026, 12, 19),
        newId: () => 'id-${ids++}',
        idleUnload: const Duration(minutes: 5),
      );

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_divers');
    engine = FakeEngine();
    divers = DiverMarkRepository(database: local);
    identifications = MediaIdentificationRepository(database: library);
    installed = pack(people: true);
    generation = 0;
    ids = 0;
    reconciled.clear();
    diverDetectionEnabled = true;
    addTearDown(resetDiverDetectionEnabled);
    service = serviceWith(divers);
  });
  tearDown(() async {
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  /// The photo's fish run made, with the diver model not looking.
  Future<void> fishOnly(String id) async {
    engine.analysisPeople = null;
    await service.request(photo(id));
    expect(await identifications.runFor(id), isNotNull);
    expect(await divers.checkFor(id), isNull);
  }

  test('a current fish run and no check run only the diver call', () async {
    await fishOnly('m1');
    final run = await identifications.runFor('m1');
    final rows = await identifications.forMedia('m1');
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [_diver],
    );

    await service.request(photo('m1'));

    expect(engine.peopleChecked, ['/photos/m1.jpeg']);
    expect(engine.analysed, ['/photos/m1.jpeg']);
    expect(await identifications.runFor('m1'), run);
    expect(await identifications.forMedia('m1'), rows);
    final check = (await divers.checkFor('m1'))!;
    expect(check.marks, [_diver]);
    expect(check.peopleDetectorId, isNotEmpty);
  });

  test('a fish analysis stores its people as the check', () async {
    engine.analysisPeople = const [_diver];

    await service.request(photo('m1'));

    expect(engine.peopleChecked, isEmpty);
    expect((await divers.checkFor('m1'))!.marks, [_diver]);
  });

  test(
    'a diver check that cannot be stored never fails the fish scan',
    () async {
      await service.dispose();
      service = serviceWith(_UnwritableDivers(local));
      engine.analysisPeople = const [_diver];

      await service.request(photo('m1'));

      // The fish the engine found are named and saved all the same.
      expect(await identifications.runFor('m1'), isNotNull);
      expect(await identifications.forMedia('m1'), isNotEmpty);
      expect(await divers.checkFor('m1'), isNull);
    },
  );

  test(
    'a failed people result stores no check and is tried after a reload',
    () async {
      await fishOnly('m1');
      engine.peopleReply = const PeopleAnalysis(
        imageWidth: 4000,
        imageHeight: 3000,
        peopleFailure: 'the model broke',
      );

      await service.request(photo('m1'));
      expect(await divers.checkFor('m1'), isNull);
      // The engine has turned the people detector off until the models
      // load again: no photo is read for it meanwhile.
      await service.request(photo('m1'));
      expect(engine.peopleChecked, hasLength(1));

      await service.packChanged();
      await service.request(photo('m1'));

      expect(engine.peopleChecked, hasLength(2));
    },
  );

  test(
    'while the diver model is off nothing counts as needing divers',
    () async {
      await fishOnly('m1');
      expect(await service.diversNeeded([photo('m1')]), {'m1'});
      engine.peopleReply = const PeopleAnalysis(
        imageWidth: 4000,
        imageHeight: 3000,
        peopleFailure: 'the model broke',
      );

      await service.request(photo('m1'));

      // A run would do nothing for it until the models load again, so it is
      // not offered as work meanwhile.
      expect(await service.diversNeeded([photo('m1')]), isEmpty);
      await service.packChanged();
      expect(await service.diversNeeded([photo('m1')]), {'m1'});
    },
  );

  test('an empty people list stores a check with no marks', () async {
    await fishOnly('m1');
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [],
    );

    await service.request(photo('m1'));
    await service.request(photo('m1'));

    expect((await divers.checkFor('m1'))!.marks, isEmpty);
    expect(engine.peopleChecked, hasLength(1));
  });

  test('a run job checks a current photo for divers', () async {
    await fishOnly('m1');
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [_diver],
    );

    await service.requestFromRun(
      photo('m1'),
      resolveImage: (item) async =>
          IdentificationImage.path('/photos/${item.id}.jpeg'),
      resolveVideo: (_) async => null,
    );

    expect(engine.peopleChecked, ['/photos/m1.jpeg']);
    expect(await divers.checkFor('m1'), isNotNull);
  });

  test(
    'a pack whose diver model is not installed makes no diver call',
    () async {
      installed = pack(people: true, peopleModel: false);
      engine.analysisPeople = const [_diver];

      await service.request(photo('m1'));
      await service.request(photo('m1'));

      expect(engine.peopleChecked, isEmpty);
      expect(await divers.checkFor('m1'), isNull);
    },
  );

  test('with diver finding off nothing is checked', () async {
    diverDetectionEnabled = false;
    engine.analysisPeople = const [_diver];

    await service.request(photo('m1'));
    await service.request(photo('m1'));

    expect(engine.peopleChecked, isEmpty);
    expect(await divers.checkFor('m1'), isNull);
  });

  test('a logbook switched during the call stores nothing', () async {
    await fishOnly('m1');
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [_diver],
    );
    engine.beforePeopleReply = () async => generation++;

    await service.request(photo('m1'));

    expect(await divers.checkFor('m1'), isNull);
  });

  test('a check made with another diver model is made again', () async {
    await fishOnly('m1');
    await divers.store('m1', 'an-older-diver-model', const []);
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [_diver],
    );

    await service.request(photo('m1'));

    expect(engine.peopleChecked, hasLength(1));
    expect(
      (await divers.checkFor('m1'))!.peopleDetectorId,
      isNot('an-older-diver-model'),
    );
  });

  test('a diver call that throws still reconciles the fish', () async {
    await fishOnly('m1');
    reconciled.clear();
    engine.beforePeopleReply = () async =>
        throw const VisionEngineException('decode_failed');

    await service.request(photo('m1'));

    expect(engine.peopleChecked, hasLength(1));
    expect(reconciled, ['m1']);
    expect(await divers.checkFor('m1'), isNull);
  });

  test('a photo purged during the diver call keeps no check', () async {
    await fishOnly('m1');
    engine.peopleReply = const PeopleAnalysis(
      imageWidth: 4000,
      imageHeight: 3000,
      people: [_diver],
    );
    // A delete applied by sync: the photo's fish rows go mid-call.
    engine.beforePeopleReply = () =>
        identifications.deleteForMedia(['m1'], publish: false);

    await service.request(photo('m1'));

    expect(engine.peopleChecked, hasLength(1));
    expect(await divers.checkFor('m1'), isNull);
  });

  test('a video makes no diver call', () async {
    await service.request(photo('v1', type: MediaType.video));

    expect(engine.peopleChecked, isEmpty);
    expect(await divers.checkFor('v1'), isNull);
  });
}
