import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/species_revamp_ids.dart';

import '../../../../helpers/test_database.dart';
import 'species_gallery_fixtures.dart';
import 'species_revamp_test_db.dart';

void main() {
  late AppDatabase db;
  late SpeciesCoverRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = SpeciesCoverRepository();
    await insertTestDiver('diver-a');
    await insertTestDiver('diver-b');
    await insertTestSpecies(id: 'grouper', name: 'Grouper');
    await insertTestSpecies(id: 'snapper', name: 'Snapper');
  });
  tearDown(tearDownTestDatabase);

  test('set then read', () async {
    await repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm1',
      identificationId: 'i1',
    );

    expect(await repository.coversFor('diver-a'), {
      'grouper': const SpeciesCover(
        speciesId: 'grouper',
        mediaId: 'm1',
        identificationId: 'i1',
      ),
    });
    expect(await repository.coversFor('diver-b'), isEmpty);
  });

  test('set again replaces, one row', () async {
    await repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm1',
      identificationId: 'i1',
    );
    await repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm2',
    );

    final covers = await repository.coversFor('diver-a');
    expect(covers['grouper']!.mediaId, 'm2');
    expect(covers['grouper']!.identificationId, isNull);
    expect(await db.select(db.speciesCovers).get(), hasLength(1));
  });

  group('replacing the cover the diver saw', () {
    Future<void> replace(SpeciesCover? replacing) => repository.replaceCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm2',
      replacing: replacing,
    );
    Future<void> set(String mediaId, [String? crop]) => repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: mediaId,
      identificationId: crop,
    );
    Future<SpeciesCover?> now() async =>
        (await repository.coversFor('diver-a'))['grouper'];

    test('sets it over that one, or over none', () async {
      await replace(null);
      expect((await now())!.mediaId, 'm2');

      await set('m1', 'i1');
      await replace(await now());
      expect(
        await now(),
        const SpeciesCover(speciesId: 'grouper', mediaId: 'm2'),
      );
    });

    test('sets it when that one was cleared since', () async {
      await set('m1');
      final seen = await now();
      await repository.clearCover(diverId: 'diver-a', speciesId: 'grouper');
      await replace(seen);
      expect((await now())!.mediaId, 'm2');
    });

    test('keeps one chosen since, another crop of a photo included', () async {
      await set('m1', 'i1');
      for (final seen in [
        null,
        const SpeciesCover(speciesId: 'grouper', mediaId: 'm0'),
        const SpeciesCover(speciesId: 'grouper', mediaId: 'm1'),
      ]) {
        await expectLater(
          replace(seen),
          throwsA(isA<SpeciesCoverChangedException>()),
        );
      }
      expect(
        await now(),
        const SpeciesCover(
          speciesId: 'grouper',
          mediaId: 'm1',
          identificationId: 'i1',
        ),
      );
    });
  });

  test('clear empties the row instead of deleting it', () async {
    await repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm1',
    );
    await repository.clearCover(diverId: 'diver-a', speciesId: 'grouper');

    expect(await repository.coversFor('diver-a'), isEmpty);
    final rows = await db.select(db.speciesCovers).get();
    expect(rows.single.mediaId, isNull);
    expect(await deletedRecords(db, 'speciesCovers'), isEmpty);
  });

  test('two devices setting a cover converge on one id', () async {
    expect(
      speciesCoverId('diver-a', 'grouper'),
      speciesCoverId('diver-a', 'grouper'),
    );
    expect(
      speciesCoverId('diver-a', 'grouper'),
      isNot(speciesCoverId('diver-a', 'snapper')),
    );
    expect(
      speciesCoverId('diver-a', 'grouper'),
      isNot(speciesPracticeId('diver-a', 'grouper')),
    );
  });

  test('a write stamps the clock and marks the row pending', () async {
    await repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm1',
    );

    final row = await db.select(db.speciesCovers).getSingle();
    expect(row.hlc, isNotNull);
    expect(await pendingRecords(db, 'speciesCovers'), [row.id]);
  });

  test('quick successive covers keep the last one chosen', () async {
    final first = repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm1',
    );
    final second = repository.setCover(
      diverId: 'diver-a',
      speciesId: 'grouper',
      mediaId: 'm2',
    );
    await Future.wait([first, second]);
    expect((await repository.coversFor('diver-a'))['grouper']!.mediaId, 'm2');
  });
}
