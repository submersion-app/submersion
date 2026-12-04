import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart'
    as domain;

import '../../../helpers/test_database.dart';

/// Issue #5274. The catalog upgrade folds a custom species into the
/// built-in row with its scientific name, but a peer still on the old
/// catalog goes on sending the custom row and sightings of it. Applying
/// those has to fold them too, or the duplicate comes back.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    SyncClock.instance.reset();
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    SpeciesSeedService.overrideCatalog(
      const BundledSpeciesCatalog(
        version: 4,
        species: [
          domain.Species(
            id: 'sp_red_scorpionfish',
            commonName: 'Red Scorpionfish',
            scientificName: 'Scorpaena scrofa',
            category: SpeciesCategory.fish,
            isBuiltIn: true,
          ),
        ],
      ),
    );
    await SpeciesRepository().seedBuiltInSpecies();
  });

  tearDown(() async {
    SpeciesSeedService.clearCache();
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  SyncService buildService() =>
      SyncService(syncRepository: SyncRepository(), serializer: serializer);

  /// A peer's custom "Drachenkopf" and one sighting of it, with rows shaped
  /// by this device's own serializer.
  Future<SyncPayload> peerPayload() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final repository = SpeciesRepository();
    final template = await repository.createSpecies(
      id: 'template',
      commonName: 'Drachenkopf',
      scientificName: 'Scorpaena scrofa',
      category: SpeciesCategory.fish,
    );
    final sighting = await repository.addSighting(
      diveId: 'd1',
      speciesId: template.id,
    );
    final species = (await serializer.fetchRecord('species', 'template'))!;
    final sightingRow = (await serializer.fetchRecord(
      'sightings',
      sighting.id,
    ))!;
    // Only the peer's rows stay; the template is gone before the apply.
    await db.delete(db.sightings).go();
    await db.customStatement("DELETE FROM species WHERE id = 'template'");
    final updatedAt = now + 60000;
    final hlc = Hlc(updatedAt, 0, 'peer-dev').toString();
    final data = SyncData(
      species: [
        {...species, 'id': 'peer-custom', 'updatedAt': updatedAt, 'hlc': hlc},
      ],
      sightings: [
        {
          ...sightingRow,
          'id': 'peer-sighting',
          'speciesId': 'peer-custom',
          'updatedAt': updatedAt,
          'hlc': hlc,
        },
      ],
    );
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: 9000,
      deviceId: 'peer-dev',
      checksum: sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString(),
      data: data,
      deletions: const {},
    );
  }

  Future<void> expectFolded() async {
    final custom = await (db.select(
      db.species,
    )..where((t) => t.id.equals('peer-custom'))).getSingleOrNull();
    expect(custom, isNull);
    final sighting = await (db.select(
      db.sightings,
    )..where((t) => t.id.equals('peer-sighting'))).getSingle();
    expect(sighting.speciesId, 'sp_red_scorpionfish');
  }

  Future<String> asBaseFile(SyncPayload payload) async {
    final dir = await Directory.systemTemp.createTemp('custom_species_twin');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));
    return file.path;
  }

  test('a payload carrying a custom twin folds it', () async {
    await buildService().debugApplyPayload(await peerPayload());

    await expectFolded();
  });

  test('a base file carrying a custom twin folds it', () async {
    final payload = await peerPayload();

    await buildService().debugApplyBaseFile(await asBaseFile(payload));

    await expectFolded();
  });
}
