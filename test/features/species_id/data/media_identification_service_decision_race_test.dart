import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// Holds the next read of a photo's identifications with its run, once armed, until
/// [release]: the read has happened, so its caller goes on with rows that
/// may be stale by then.
class _HeldReadRepository extends MediaIdentificationRepository {
  _HeldReadRepository(AppDatabase database) : super(database: database);

  bool _armed = false;
  final _gate = Completer<void>();
  final reading = Completer<void>();

  void arm() => _armed = true;
  void release() => _gate.complete();

  @override
  Future<(MediaIdentificationRun?, List<MediaIdentification>)> forMediaWithRun(
    String mediaId,
  ) async {
    final found = await super.forMediaWithRun(mediaId);
    if (_armed) {
      _armed = false;
      reading.complete();
      await _gate.future;
    }
    return found;
  }
}

/// A dismissal and a reconcile of the same photo run one after the other,
/// so a reconcile that read the rows first cannot write its stale decision
/// over the dismissal (issue #5165).
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late _HeldReadRepository identifications;
  late MediaIdentificationService service;
  late LoadedPack installed;
  Completer<void>? reading;
  Completer<void>? readable;
  var tagged = const [TaggedSpecies(speciesId: 'sp_x')];
  var ids = 0;

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_race');
    identifications = _HeldReadRepository(library);
    ids = 0;
    installed = pack();
    reading = null;
    readable = null;
    tagged = const [TaggedSpecies(speciesId: 'sp_x')];
    service = MediaIdentificationService(
      engine: FakeEngine(),
      loadPack: () async => installed,
      identifications: identifications,
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      resolveImage: (item) async {
        // Held, once armed: the analysis has read the rows by now.
        reading?.complete();
        await readable?.future;
        return IdentificationImage.path('/photos/${item.id}.jpeg');
      },
      taggedSpecies: (_) async => tagged,
      enabled: () => true,
      runEnabled: () => true,
      databaseGeneration: () => 0,
      now: () => DateTime.utc(2026, 12, 7),
      newId: () => 'id-${ids++}',
      idleUnload: const Duration(milliseconds: 50),
    );
  });
  tearDown(() async {
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  test('a dismissal made while a reconcile is reading stays', () async {
    await service.request(photo('m1'));
    final row = (await identifications.forMedia('m1')).single;
    await service.claim('m1', row.id, 'sp_x');

    identifications.arm();
    final reconciling = service.reconcile('m1');
    await identifications.reading.future;
    final rejecting = service.reject('m1', [row.id]);
    // Let the dismissal run as far as it can while the reconcile is held.
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    identifications.release();
    await Future.wait([reconciling, rejecting]);

    expect(
      (await identifications.forMedia('m1')).single.decision,
      IdentificationDecision.rejected,
    );
  });

  test('a reconcile after a dismissal leaves it dismissed', () async {
    await service.request(photo('m1'));
    final row = (await identifications.forMedia('m1')).single;
    await service.claim('m1', row.id, 'sp_x');
    await service.reconcile('m1');
    expect(
      (await identifications.forMedia('m1')).single.decision,
      IdentificationDecision.accepted,
    );

    await service.reject('m1', [row.id]);
    await service.reconcile('m1');
    expect(
      (await identifications.forMedia('m1')).single.decision,
      IdentificationDecision.rejected,
    );
  });

  test('a dismissal made while the photo is analysed again is carried to '
      'the fresh detection', () async {
    await service.request(photo('m1'));
    final row = (await identifications.forMedia('m1')).single;
    await service.claim('m1', row.id, 'sp_x');
    await service.reconcile('m1');

    installed = pack(detector: 'det-b');
    await service.packChanged();
    reading = Completer<void>();
    readable = Completer<void>();
    final analysing = service.request(photo('m1'));
    await reading!.future;
    await service.reject('m1', [row.id]);
    readable!.complete();
    await analysing;

    final fresh = (await identifications.forMedia('m1')).single;
    expect(fresh.id, isNot(row.id));
    expect(fresh.decision, IdentificationDecision.rejected);
  });

  test('a fresh analysis brings a dismissed pill back as a suggestion, '
      'not accepted, while its species stays tagged', () async {
    // Tagged by name: the app's best guess for the fish matches the tag.
    tagged = const [TaggedSpecies(speciesId: 'sp_queen_parrotfish')];
    await service.request(photo('m1'));
    final row = (await identifications.forMedia('m1')).single;
    expect(row.decision, IdentificationDecision.accepted);
    await service.reject('m1', [row.id]);

    await service.request(photo('m1'), fresh: true);
    final again = (await identifications.forMedia('m1')).single;
    expect(again.reopened, isTrue);
  });

  test('a fresh analysis brings back only what is still dismissed when it '
      'writes', () async {
    tagged = const [TaggedSpecies(speciesId: 'sp_queen_parrotfish')];
    await service.request(photo('m1'));
    final row = (await identifications.forMedia('m1')).single;
    await service.reject('m1', [row.id]);

    reading = Completer<void>();
    readable = Completer<void>();
    final analysing = service.request(photo('m1'), fresh: true);
    await reading!.future;
    // Accepted again meanwhile, as a sync from another device would.
    await identifications.updateDecisions([
      row.copyWith(
        decision: IdentificationDecision.accepted,
        decidedSpeciesId: 'sp_queen_parrotfish',
        decidedAt: DateTime.utc(2026, 12, 7, 1),
      ),
    ]);
    readable!.complete();
    await analysing;

    final again = (await identifications.forMedia('m1')).single;
    expect(again.decision, IdentificationDecision.accepted);
  });
}
