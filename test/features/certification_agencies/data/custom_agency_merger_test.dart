import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certification_agencies/data/services/custom_agency_merger.dart';

import '../../../helpers/test_database.dart';

/// Merging a custom agency into the built-in that now matches it (issue
/// #1648).
void main() {
  late AppDatabase db;
  late CustomCertificationRepository repo;
  late CustomAgencyMerger merger;
  late String custom;

  Future<void> insertDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion.insert(id: id, name: id, createdAt: 0, updatedAt: 0),
      );

  Future<void> insertCert(
    String id, {
    required String diverId,
    required String agency,
    String? credentials,
  }) => db.customStatement(
    'INSERT INTO certifications (id, diver_id, name, agency, '
    'additional_credentials, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, 0, 0)',
    [id, diverId, 'Card $id', agency, credentials],
  );

  Future<void> insertCourse(String id, String diverId, String agency) =>
      db.customStatement(
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
        'created_at, updated_at) VALUES (?, ?, ?, ?, 0, 0, 0)',
        [id, diverId, 'Course $id', agency],
      );

  Future<String> agencyOf(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT agency FROM $table WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<String>('agency');

  Future<List<String>> pending(String type) async =>
      (await db.select(db.syncRecords).get())
          .where((r) => r.entityType == type)
          .map((r) => r.recordId)
          .toList();

  setUp(() async {
    db = await setUpTestDatabase();
    repo = CustomCertificationRepository();
    merger = CustomAgencyMerger();
    await insertDiver('a');
    await insertDiver('b');
    // A custom IDDA can no longer be created now that IDDA is built in, so
    // insert it as a database from before issue #1648 holds it.
    custom = 'custom-idda';
    await db.customStatement(
      'INSERT INTO custom_certification_agencies (id, diver_id, name, '
      'color_argb, is_shared, created_at, updated_at) '
      "VALUES (?, 'a', 'IDDA', 4278190080, 1, 0, 0)",
      [custom],
    );
  });
  tearDown(tearDownTestDatabase);

  test('moves every reference, for every diver, to the built-in', () async {
    await insertCert('c1', diverId: 'a', agency: custom);
    await insertCert('c2', diverId: 'b', agency: custom);
    await insertCert(
      'c3',
      diverId: 'a',
      agency: 'padi',
      credentials: jsonEncode([
        {'agency': custom, 'level': 'openWater'},
      ]),
    );
    await insertCert('c4', diverId: 'a', agency: 'ssi');
    await insertCourse('k1', 'a', custom);

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    expect(await agencyOf('certifications', 'c1'), 'idda');
    expect(await agencyOf('certifications', 'c2'), 'idda');
    expect(await agencyOf('certifications', 'c4'), 'ssi');
    expect(await agencyOf('courses', 'k1'), 'idda');
    final credentials =
        (await db
                .customSelect(
                  "SELECT additional_credentials AS j FROM certifications "
                  "WHERE id = 'c3'",
                )
                .getSingle())
            .read<String>('j');
    expect(jsonDecode(credentials), [
      {'agency': 'idda', 'level': 'openWater'},
    ]);
    expect(
      await pending('certifications'),
      unorderedEquals(['c1', 'c2', 'c3']),
    );
    expect(await pending('courses'), ['k1']);
  });

  test(
    'moves an extra credential number to the built-in (issue #5734)',
    () async {
      await insertCert(
        'c5',
        diverId: 'a',
        agency: 'padi',
        credentials: jsonEncode([
          {'agency': custom, 'level': 'openWater'},
        ]),
      );
      await db.customStatement(
        'UPDATE certifications SET credential_card_numbers = ? '
        "WHERE id = 'c5'",
        [
          jsonEncode({custom: 'ID-1'}),
        ],
      );

      await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

      final numbers =
          (await db
                  .customSelect(
                    'SELECT credential_card_numbers AS j FROM certifications '
                    "WHERE id = 'c5'",
                  )
                  .getSingle())
              .read<String>('j');
      expect(jsonDecode(numbers), {'idda': 'ID-1'});
    },
  );

  test('keeps the number of a listed built-in credential, replaces a stale '
      'one and leaves unreadable numbers (issue #5734)', () async {
    for (final (id, listed) in [
      ('c6', [custom]),
      ('c7', [custom]),
      ('c8', [custom, 'idda']),
    ]) {
      await insertCert(
        id,
        diverId: 'a',
        agency: 'padi',
        credentials: jsonEncode([
          for (final agency in listed) {'agency': agency, 'level': null},
        ]),
      );
    }
    Future<void> setNumbers(String id, String raw) => db.customStatement(
      'UPDATE certifications SET credential_card_numbers = ? WHERE id = ?',
      [raw, id],
    );
    // c6 lists no IDDA credential, so its IDDA number is a stale key.
    await setNumbers('c6', jsonEncode({custom: 'ID-1', 'idda': 'ID-2'}));
    await setNumbers('c7', 'not json');
    await setNumbers('c8', jsonEncode({custom: 'ID-1', 'idda': 'ID-2'}));

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    Future<String> numbersOf(String id) async =>
        (await db
                .customSelect(
                  'SELECT credential_card_numbers AS j FROM certifications '
                  'WHERE id = ?',
                  variables: [Variable.withString(id)],
                )
                .getSingle())
            .read<String>('j');
    expect(jsonDecode(await numbersOf('c6')), {'idda': 'ID-1'});
    expect(await numbersOf('c7'), 'not json');
    expect(jsonDecode(await numbersOf('c8')), {'idda': 'ID-2'});
  });

  test('a number merged into the primary agency becomes the empty card '
      'number (issue #5734)', () async {
    // c9: a recognition of the custom agency on an IDDA card. c10: a card
    // of the custom agency that also lists IDDA with its own number.
    await insertCert(
      'c9',
      diverId: 'a',
      agency: 'idda',
      credentials: jsonEncode([
        {'agency': custom, 'level': null},
      ]),
    );
    await insertCert(
      'c10',
      diverId: 'a',
      agency: custom,
      credentials: jsonEncode([
        {'agency': 'idda', 'level': null},
      ]),
    );
    await db.customStatement(
      'UPDATE certifications SET credential_card_numbers = ? WHERE id = ?',
      [
        jsonEncode({custom: 'ID-1'}),
        'c9',
      ],
    );
    await db.customStatement(
      'UPDATE certifications SET credential_card_numbers = ? WHERE id = ?',
      [
        jsonEncode({'idda': 'ID-3'}),
        'c10',
      ],
    );

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    Future<Map<String, Object?>> rowOf(String id) async =>
        (await db
                .customSelect(
                  'SELECT card_number, credential_card_numbers FROM certifications '
                  'WHERE id = ?',
                  variables: [Variable.withString(id)],
                )
                .getSingle())
            .data;
    expect(await rowOf('c9'), {
      'card_number': 'ID-1',
      'credential_card_numbers': null,
    });
    expect(await rowOf('c10'), {
      'card_number': 'ID-3',
      'credential_card_numbers': null,
    });
  });

  test('re-parents the custom levels and deletes the agency', () async {
    final level = await repo.createLevel(
      diverId: 'a',
      agencyId: custom,
      name: 'Discovery Diver',
      isProgression: true,
      isShared: false,
    );
    await db.delete(db.syncRecords).go();

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    expect((await repo.getLevelById(level.id))?.agencyId, 'idda');
    expect(await repo.getAgencyById(custom), isNull);
    expect(await pending(CustomCertificationRepository.levelEntityType), [
      level.id,
    ]);
    final tombstones = (await db.select(db.deletionLog).get())
        .where(
          (r) => r.entityType == CustomCertificationRepository.agencyEntityType,
        )
        .map((r) => r.recordId);
    expect(tombstones, [custom]);
  });

  test("a shared agency's levels stay visible to every diver", () async {
    final level = await repo.createLevel(
      diverId: 'a',
      agencyId: custom,
      name: 'Discovery Diver',
      isProgression: true,
      isShared: false,
    );

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    expect((await repo.getLevelById(level.id))?.isShared, isTrue);
  });

  test('undecodable credentials are left alone, not a failed merge', () async {
    await insertCert('c1', diverId: 'a', agency: custom);
    await insertCert(
      'c2',
      diverId: 'a',
      agency: 'padi',
      credentials: '[{"agency":"$custom"',
    );

    await merger.merge(custom, CertificationAgency.idda, actingDiverId: 'a');

    expect(await agencyOf('certifications', 'c1'), 'idda');
    expect(await repo.getAgencyById(custom), isNull);
  });

  test('only the owner can merge, and nothing changes otherwise', () async {
    await insertCert('c1', diverId: 'b', agency: custom);
    await expectLater(
      merger.merge(custom, CertificationAgency.idda, actingDiverId: 'b'),
      throwsA(isA<CertificationNotOwnerException>()),
    );
    expect(await agencyOf('certifications', 'c1'), custom);
    expect(await repo.getAgencyById(custom), isNotNull);
  });

  test('preview counts the references and names other divers', () async {
    await insertCert('c1', diverId: 'a', agency: custom);
    await insertCert('c2', diverId: 'b', agency: custom);
    await insertCourse('k1', 'a', custom);

    final preview = await merger.preview(custom);

    expect(preview.certifications, 2);
    expect(preview.courses, 1);
    expect(preview.levels, 0);
    expect(preview.otherDiverIds(ownerId: 'a'), ['b']);
  });

  test('preview counts the custom certifications that move', () async {
    await db.customStatement(
      'INSERT INTO custom_certification_levels (id, diver_id, agency_id, '
      'name, is_progression, sort_order, is_shared, created_at, updated_at) '
      "VALUES ('l1', 'a', ?, 'Cave Explorer', 0, 0, 0, 0, 0)",
      [custom],
    );

    final preview = await merger.preview(custom);

    expect(preview.certifications, 0);
    expect(preview.levels, 1);
  });

  // The LIKE that narrows the scan also catches rows the merge leaves alone:
  // the id in another field, or credentials that do not decode.
  test('preview counts only what the merge will move', () async {
    await insertCert('c1', diverId: 'a', agency: custom);
    await insertCert(
      'c2',
      diverId: 'b',
      agency: 'padi',
      credentials: '[{"agency":"padi","level":"$custom"}]',
    );
    await insertCert(
      'c3',
      diverId: 'b',
      agency: 'padi',
      credentials: '[{"agency":"$custom"',
    );

    final preview = await merger.preview(custom);

    expect(preview.certifications, 1);
    expect(preview.otherDiverIds(ownerId: 'a'), isEmpty);
  });

  test("preview names the diver who owns a buddy's card", () async {
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('buddy1', 'b', 'Sam', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO certifications (id, buddy_id, name, agency, created_at, '
      "updated_at) VALUES ('bc1', 'buddy1', 'Card', ?, 0, 0)",
      [custom],
    );

    final preview = await merger.preview(custom);

    expect(preview.certifications, 1);
    expect(preview.otherDiverIds(ownerId: 'a'), ['b']);
  });

  test('a colour change still saves on a custom agency named like a '
      'built-in', () async {
    final existing = (await repo.getAgencyById(custom))!;
    final updated = await repo.updateAgency(
      existing.copyWith(colorArgb: 0xFF123456),
      actingDiverId: 'a',
    );
    expect(updated.colorArgb, 0xFF123456);
  });
}
