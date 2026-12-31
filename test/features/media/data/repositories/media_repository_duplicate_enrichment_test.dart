import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/outing_cover_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';
import 'species_photo_fixtures.dart';

/// A photo whose dive has two enrichment rows (issue #5787): two devices
/// that each enrich a synced photo before seeing the other's row leave two,
/// and both survive sync, which applies by id. Every read shows the photo
/// once, with the newest row, and a lookup by id never throws.
void main() {
  late AppDatabase db;
  late MediaRepository media;
  final links = MediaOwnerLinkRepository();

  Future<void> enrichment(
    String id, {
    required String mediaId,
    String diveId = 'd1',
    required double depth,
    required int createdAt,
  }) => db
      .into(db.mediaEnrichment)
      .insert(
        MediaEnrichmentCompanion.insert(
          id: id,
          mediaId: mediaId,
          diveId: diveId,
          depthMeters: Value(depth),
          createdAt: createdAt,
        ),
      );

  Future<int> rowsFor(String mediaId) async => (await (db.select(
    db.mediaEnrichment,
  )..where((t) => t.mediaId.equals(mediaId))).get()).length;

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await enrichment('e-old', mediaId: 'p1', depth: 12, createdAt: 1000);
    await enrichment('e-new', mediaId: 'p1', depth: 14, createdAt: 2000);
  });

  tearDown(tearDownTestDatabase);

  test('getMediaById returns the photo with its newest row', () async {
    final item = await media.getMediaById('p1');

    expect(item, isNotNull);
    expect(item!.enrichment?.depthMeters, 14);
  });

  test('getMediaByIds lists the photo once', () async {
    final items = await media.getMediaByIds(['p1']);

    expect(items.map((i) => i.id), ['p1']);
    expect(items.single.enrichment?.depthMeters, 14);
  });

  test('getMediaForDive lists the photo once', () async {
    final items = await media.getMediaForDive('d1');

    expect(items.map((i) => i.id), ['p1']);
    expect(items.single.enrichment?.depthMeters, 14);
  });

  test('two rows with the same time: one is picked, the same each '
      'read', () async {
    await enrichment('e-tie', mediaId: 'p1', depth: 16, createdAt: 2000);

    final items = await media.getMediaByIds(['p1']);
    final single = await media.getMediaById('p1');
    final stored = await media.getEnrichmentForMedia('p1');

    expect(items, hasLength(1));
    expect(items.single.enrichment?.depthMeters, 16);
    expect(single!.enrichment?.depthMeters, 16);
    expect(stored!.depthMeters, 16);
  });

  test('outing covers list the photo once, with the row of its first '
      'dive', () async {
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11));
    await enrichment(
      'e-d2',
      mediaId: 'p1',
      diveId: 'd2',
      depth: 30,
      createdAt: 3000,
    );

    final items = await OutingCoverRepository().getMediaByIds(['p1']);

    expect(items.map((i) => i.id), ['p1']);
    expect(items.single.enrichment?.depthMeters, 14);
  });

  group('saveEnrichment', () {
    domain.MediaEnrichment value(double depth) => domain.MediaEnrichment(
      id: '',
      mediaId: 'p1',
      diveId: 'd1',
      depthMeters: depth,
      matchConfidence: domain.MatchConfidence.exact,
      createdAt: DateTime.utc(2024, 1, 10),
    );

    test('updates a photo that already has two rows, which reads then '
        'show', () async {
      await media.saveEnrichment(value(20));

      expect((await media.getMediaById('p1'))!.enrichment?.depthMeters, 20);
      expect(await rowsFor('p1'), 2);
    });

    test('for another dive the photo is on, adds a row and keeps the '
        'first dive\'s', () async {
      await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11));
      await links.link('p1', const MediaOwnerRef(MediaOwnerKind.dive, 'd2'));

      await media.saveEnrichment(value(25).copyWith(diveId: 'd2'));

      final byDive = {
        for (final r in await (db.select(
          db.mediaEnrichment,
        )..where((t) => t.mediaId.equals('p1'))).get())
          r.diveId,
      };
      expect(byDive, {'d1', 'd2'});
      expect((await media.getMediaById('p1'))!.enrichment?.depthMeters, 14);
    });

    test('for a dive the photo moved to, re-points the row of the dive it '
        'left', () async {
      await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11));
      await links.link('p1', const MediaOwnerRef(MediaOwnerKind.dive, 'd2'));
      await links.unlink('p1', const MediaOwnerRef(MediaOwnerKind.dive, 'd1'));

      await media.saveEnrichment(value(25).copyWith(diveId: 'd2'));

      final rows = await (db.select(
        db.mediaEnrichment,
      )..where((t) => t.mediaId.equals('p1'))).get();
      expect(rows.where((r) => r.diveId == 'd2'), hasLength(1));
      expect(rows, hasLength(2));
      expect((await media.getMediaById('p1'))!.enrichment?.depthMeters, 25);
    });

    test('two at once for a photo with none leave one row', () async {
      await insertTestMedia(id: 'p2', diveId: 'd1');
      final first = value(20).copyWith(mediaId: 'p2');
      final second = value(22).copyWith(mediaId: 'p2');

      await Future.wait([
        media.saveEnrichment(first),
        media.saveEnrichments([second]),
      ]);

      expect(await rowsFor('p2'), 1);
    });
  });
}
