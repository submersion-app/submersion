import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/constants/dive_center_field.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/table_editor/domain/table_draft.dart';
import 'package:submersion/features/table_editor/entities/center_table_editor_entity.dart';

import '../../../helpers/test_database.dart';

/// Refuses the one-at-a-time read a batch of centers must not make.
class _NoSingleReads extends DiveCenterRepository {
  @override
  Future<DiveCenter?> getDiveCenterById(String id) =>
      throw StateError('read $id on its own');
}

/// The centers tab (#3422): plain columns, coordinates stored as two
/// independent values.
void main() {
  late DiveCenterRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    repo = DiveCenterRepository();
  });

  tearDown(() async => tearDownTestDatabase());

  Future<void> seed(String id) => repo.createDiveCenter(
    DiveCenter(
      id: id,
      name: 'Center $id',
      latitude: 1,
      longitude: 2,
      phone: '123',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ),
  );

  Future<DiveCenterRow> row(String id) async =>
      (center: (await repo.getDiveCenterById(id))!, diveCount: 0);

  TableDraft draft(String id, DiveCenterField f, Object? original, Object? v) =>
      TableDraft(entityId: id, fieldName: f.name, original: original, value: v);

  test('editing a cell keeps the center logo', () async {
    await seed('c1');
    final withLogo = (await repo.getDiveCenterById(
      'c1',
    ))!.copyWith(logo: Uint8List.fromList([4, 5, 6]));
    await repo.updateDiveCenter(withLogo);
    final e = CenterTableEditorEntity(repo: repo);

    await e.save(
      {
        'c1': [draft('c1', DiveCenterField.phone, '123', '456')],
      },
      {'c1': await row('c1')},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.phone, '456');
    expect(after.logo, [4, 5, 6]);
  });

  // Issue #5660.
  test('save writes, keeps and clears the WhatsApp number', () async {
    await seed('c1');
    final e = CenterTableEditorEntity(repo: repo);
    expect(e.columnFor(DiveCenterField.whatsapp), isNotNull);
    Future<DiveCenter> save(DiveCenterField field, Object? value) async {
      await e.save(
        {
          'c1': [draft('c1', field, null, value)],
        },
        {'c1': await row('c1')},
      );
      return (await repo.getDiveCenterById('c1'))!;
    }

    expect(
      (await save(DiveCenterField.whatsapp, '+62 812')).whatsapp,
      '+62 812',
    );
    expect((await save(DiveCenterField.phone, '456')).whatsapp, '+62 812');
    expect((await save(DiveCenterField.whatsapp, null)).whatsapp, isNull);
  });

  // Issue #5661.
  test('editing a cell keeps the affiliation numbers', () async {
    await seed('c1');
    await repo.updateDiveCenter(
      (await repo.getDiveCenterById('c1'))!.copyWith(
        affiliations: const ['SSI'],
        affiliationNumbers: const {'SSI': '810100'},
      ),
    );
    final e = CenterTableEditorEntity(repo: repo);

    await e.save(
      {
        'c1': [draft('c1', DiveCenterField.phone, '123', '456')],
      },
      {'c1': await row('c1')},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.phone, '456');
    expect(after.affiliationNumbers, {'SSI': '810100'});
  });

  test('editing a cell keeps the center stamp', () async {
    await seed('c1');
    final withStamp = (await repo.getDiveCenterById(
      'c1',
    ))!.copyWith(stampSvg: '<svg/>');
    await repo.updateDiveCenter(withStamp);
    final e = CenterTableEditorEntity(repo: repo);

    await e.save(
      {
        'c1': [draft('c1', DiveCenterField.phone, '123', '456')],
      },
      {'c1': await row('c1')},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.phone, '456');
    expect(after.stampSvg, '<svg/>');
  });

  test('editing a cell keeps the opening hours', () async {
    await seed('c1');
    final hours = OpeningHours(alwaysOpen: true, note: 'Ring the bell');
    await repo.updateDiveCenter(
      (await repo.getDiveCenterById('c1'))!.copyWith(openingHours: hours),
    );

    await CenterTableEditorEntity(repo: repo).save(
      {
        'c1': [draft('c1', DiveCenterField.phone, '123', '456')],
      },
      {'c1': await row('c1')},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.phone, '456');
    expect(after.openingHours, hours);
  });

  test('save clears a coordinate when the draft is null', () async {
    await seed('c1');
    final e = CenterTableEditorEntity(repo: repo);
    final r = await row('c1');

    await e.save(
      {
        'c1': [draft('c1', DiveCenterField.latitude, 1.0, null)],
      },
      {'c1': r},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.latitude, isNull);
    expect(after.longitude, 2);
  });

  test('save writes name, phone and rating', () async {
    await seed('c1');
    final e = CenterTableEditorEntity(repo: repo);
    final r = await row('c1');

    await e.save(
      {
        'c1': [
          draft('c1', DiveCenterField.centerName, 'Center c1', 'Blue Divers'),
          draft('c1', DiveCenterField.phone, '123', '456'),
          draft('c1', DiveCenterField.rating, null, 4.0),
        ],
      },
      {'c1': r},
    );

    final after = (await repo.getDiveCenterById('c1'))!;
    expect(after.name, 'Blue Divers');
    expect(after.phone, '456');
    expect(after.rating, 4);
    expect(e.nameOf(r), 'Center c1');
    expect(e.columnFor(DiveCenterField.diveCount), isNull);
  });

  test('reload returns fresh rows by id', () async {
    await seed('c1');
    final fresh = await CenterTableEditorEntity(repo: repo).reload(['c1']);

    expect(fresh.single.center.id, 'c1');
  });

  test('reload reads a batch together, passing over a missing one', () async {
    await seed('c1');
    await seed('c2');

    final fresh = await CenterTableEditorEntity(
      repo: _NoSingleReads(),
    ).reload(['c1', 'c2', 'gone']);

    expect(fresh.map((r) => r.center.id), unorderedEquals(['c1', 'c2']));
  });
}
