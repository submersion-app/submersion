import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide DiveSite;
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/site_writes.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

class _ReadOnlyStamper extends LibraryEditStamper {
  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async => false;
}

class _EditorStamper extends LibraryEditStamper {
  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async => true;
}

void main() {
  late AppDatabase db;
  late RecordHarness h;
  late SiteWrites writes;

  Future<void> site(String id, String? owner, {String? library}) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: id,
          createdAt: kSeedTime,
          updatedAt: kSeedTime,
          diverId: Value(owner),
          country: const Value('Belize'),
          hazards: const Value('Strong current'),
          latitude: const Value(17.3),
          longitude: const Value(-87.5),
          sharedLibraryId: Value(library),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    h = RecordHarness(db);
    await seedTwoDivers(db);
    writes = SiteWrites(RecordRepositories());
    await site('s1', kDiverA);
  });

  tearDown(() => tearDownTestDatabase());

  test('update writes only the named columns', () async {
    await writes.update(
      's1',
      kDiverA,
      const RecordUpdate(values: {'name': 'Blue Hole'}),
    );

    final doc = (await h.one('sites', 's1'))!;
    expect(doc['name'], 'Blue Hole');
    expect(doc['country'], 'Belize');
    expect(doc['latitude'], 17.3);
  });

  test('null clears a nullable column', () async {
    await writes.update(
      's1',
      kDiverA,
      const RecordUpdate(values: {'hazards': null, 'country': null}),
    );

    final doc = (await h.one('sites', 's1'))!;
    expect(doc['hazards'], isNull);
    expect(doc['country'], isNull);
  });

  test('every codec key has a column', () async {
    const samples = <String, Object?>{
      'name': 'Blue Hole',
      'description': 'A sinkhole',
      'latitude': 17.316,
      'longitude': -87.535,
      'min_depth_m': 5.0,
      'max_depth_m': 40.0,
      'difficulty': 'advanced',
      'water_type': 'salt',
      'country': 'Belize',
      'region': 'Lighthouse Reef',
      'city': 'Belize City',
      'island': 'Half Moon Caye',
      'body_of_water': 'Caribbean',
      'rating': 4.5,
      'notes': 'Dive early',
      'hazards': 'Depth',
      'access_notes': 'Boat only',
      'mooring_number': 'M4',
      'shore_bearing_deg': 275.0,
      'parking_info': 'Marina',
      'street_address': 'Coast Road 1',
      'phone': '+501 555 0100',
      'email': 'dive@bluehole.bz',
      'website': 'bluehole.bz',
      'opening_hours': {'v': 1, 'alwaysOpen': true, 'schedules': <Object?>[]},
      'altitude_m': 12.0,
      'entry_methods': ['shore', 'boat'],
      'exit_methods': ['boat'],
      'dive_type_ids': ['wreck'],
      'is_shared': true,
    };
    // The cover needs a photo that may stand for the site
    // (cover_writes_test.dart).
    expect({...samples.keys, 'cover_media_id'}, writes.fields.keys.toSet());

    await writes.update('s1', kDiverA, const RecordUpdate(values: samples));

    final doc = (await h.one('sites', 's1'))!;
    for (final MapEntry(:key, :value) in samples.entries) {
      expect(doc[key], value, reason: key);
    }
  });

  group('bearing to shore (issue #5686)', () {
    test('is held on the compass', () {
      final codec = writes.fields['shore_bearing_deg']!;
      expect(codec.parse(275), 275);
      expect(codec.parse(360), 0);
      expect(codec.parse(-10), 350);
      expect(codec.parse(null), isNull);
    });

    test('takes only a number', () {
      expect(
        () => writes.fields['shore_bearing_deg']!.parse('west'),
        throwsA(isA<FieldRefusal>()),
      );
    });

    test('says what it takes', () {
      expect(writes.fields['shore_bearing_deg']!.describe, contains('360'));
    });

    test('null clears it', () async {
      await writes.update(
        's1',
        kDiverA,
        const RecordUpdate(values: {'shore_bearing_deg': 90}),
      );
      expect((await h.one('sites', 's1'))!['shore_bearing_deg'], 90);

      await writes.update(
        's1',
        kDiverA,
        const RecordUpdate(values: {'shore_bearing_deg': null}),
      );
      expect((await h.one('sites', 's1'))!['shore_bearing_deg'], isNull);
    });
  });

  group('contact details and hours (issue #5073)', () {
    test('a website that will not open is refused', () {
      expect(
        () => writes.fields['website']!.parse('javascript:alert(1)'),
        throwsA(isA<FieldRefusal>()),
      );
      expect(writes.fields['website']!.parse('bluehole.bz'), 'bluehole.bz');
    });

    test('a long website is accepted', () {
      final long = 'https://stoneycove.com/book?${'x' * 280}';
      expect(writes.fields['website']!.parse(long), long);
    });

    test('an email that is not one is refused', () {
      expect(
        () => writes.fields['email']!.parse('nope'),
        throwsA(isA<FieldRefusal>()),
      );
    });

    test('opening hours that cannot be read are refused', () {
      final codec = writes.fields['opening_hours']!;
      expect(() => codec.parse('Mon-Fri 9-5'), throwsA(isA<FieldRefusal>()));
      expect(() => codec.parse({'v': 1}), throwsA(isA<FieldRefusal>()));
      expect(codec.parse(null), isNull);
    });

    test('opening hours are stored normalised', () async {
      await writes.update(
        's1',
        kDiverA,
        const RecordUpdate(
          values: {
            'opening_hours': {
              'schedules': [
                {
                  'name': '  Summer ',
                  'days': {
                    'sat': [
                      [900, 960],
                      [600, 840],
                    ],
                  },
                },
              ],
            },
          },
        ),
      );

      final doc = (await h.one('sites', 's1'))!;
      expect(doc['opening_hours'], {
        'v': 1,
        'alwaysOpen': false,
        'schedules': [
          {
            'name': 'Summer',
            'days': {
              'sat': [
                [600, 840],
                [900, 960],
              ],
            },
          },
        ],
      });
    });

    // Validated, not trimmed to what reads: a part left out would change
    // what the site says without the agent knowing (review).
    group('opening hours with a part that cannot be read are refused', () {
      Object? parse(Object? raw) => writes.fields['opening_hours']!.parse(raw);
      Map<String, Object?> withSchedule(Map<String, Object?> schedule) => {
        'v': 1,
        'schedules': [schedule],
      };

      test('a range that closes before it opens', () {
        expect(
          () => parse(
            withSchedule({
              'days': {
                'sat': [
                  [900, 800],
                ],
              },
            }),
          ),
          throwsA(isA<FieldRefusal>()),
        );
      });

      test('a season it cannot read', () {
        expect(
          () => parse(
            withSchedule({
              'season': {'start': '4-1', 'end': '10-31'},
              'days': {'sat': '24h'},
            }),
          ),
          throwsA(isA<FieldRefusal>()),
        );
      });

      test('a day or key it does not know', () {
        expect(
          () => parse(
            withSchedule({
              'days': {'monday': '24h'},
            }),
          ),
          throwsA(isA<FieldRefusal>()),
        );
        expect(
          () => parse({'v': 1, 'always_open': true, 'alwaysOpen': true}),
          throwsA(isA<FieldRefusal>()),
        );
      });

      // The editor refuses these too; ranges that only touch are fine.
      test('ranges that overlap, naming the day', () {
        Map<String, Object?> sat(int secondOpens) => withSchedule({
          'days': {
            'sat': [
              [480, 720],
              [secondOpens, 1020],
            ],
          },
        });
        expect(
          () => parse(sat(660)),
          throwsA(
            isA<FieldRefusal>().having(
              (e) => e.reason,
              'reason',
              contains('sat'),
            ),
          ),
        );
        expect(parse(sat(720)), isA<String>());
      });

      // A newer version would be stored as sent, unchecked.
      test('a version other than this one', () {
        expect(
          () => parse({'v': 2, 'alwaysOpen': true}),
          throwsA(isA<FieldRefusal>()),
        );
      });
    });
  });

  test('clearing both coordinates clears the position', () async {
    await writes.update(
      's1',
      kDiverA,
      const RecordUpdate(values: {'latitude': null, 'longitude': null}),
    );

    final doc = (await h.one('sites', 's1'))!;
    expect(doc['latitude'], isNull);
    expect(doc['longitude'], isNull);
  });

  test('one coordinate alone is blocked', () async {
    final block = await writes.refuse(
      const WriteCheck(
        kind: ChangeKind.update,
        id: 's1',
        ownerId: kDiverA,
        values: {'latitude': null},
        document: {'latitude': 17.3, 'longitude': -87.5},
      ),
    );

    expect(block?.reason, BlockReason.invalidValue);
  });

  test('create returns an id the record reads back under', () async {
    final id = await writes.create(kDiverA, {
      'name': 'Reef Wall',
      'max_depth_m': 30.0,
    });

    final doc = (await h.one('sites', id))!;
    expect(doc['name'], 'Reef Wall');
    expect(doc['max_depth_m'], 30.0);
  });

  test('delete removes the row', () async {
    await writes.delete('s1', kDiverA);

    expect(await h.one('sites', 's1'), isNull);
  });

  test('deleting another profile\'s site is refused', () async {
    expect(
      () => writes.delete('s1', kDiverB),
      throwsA(
        isA<AgentToolException>().having(
          (e) => e.code,
          'code',
          AgentToolErrorCode.writeRefused,
        ),
      ),
    );
  });

  group('a library site the owner may not edit', () {
    late SiteWrites readOnly;
    final document = {'shared_library_id': 'lib-1'};

    setUp(() {
      readOnly = SiteWrites(RecordRepositories(), stamper: _ReadOnlyStamper());
    });

    test('is refused for a library field', () async {
      final block = await readOnly.refuse(
        WriteCheck(
          kind: ChangeKind.update,
          id: 's1',
          ownerId: kDiverA,
          values: const {'name': 'Renamed'},
          document: document,
        ),
      );

      expect(block?.reason, BlockReason.notPermitted);
    });

    test('is refused for a delete', () async {
      final block = await readOnly.refuse(
        WriteCheck(
          kind: ChangeKind.delete,
          id: 's1',
          ownerId: kDiverA,
          document: document,
        ),
      );

      expect(block?.reason, BlockReason.notPermitted);
    });

    // replaceTags and removeExpectedSpecies skip such a site without a word,
    // so its links are refused in the preview.
    test('is refused for a tag or expected species change', () async {
      for (final relation in ['tags', 'expected_species']) {
        final block = await readOnly.refuse(
          WriteCheck(
            kind: ChangeKind.update,
            id: 's1',
            ownerId: kDiverA,
            relations: {
              relation: const RelationDelta(remove: {'x1'}),
            },
            document: document,
          ),
        );

        expect(block?.reason, BlockReason.notPermitted, reason: relation);
      }
    });

    test('keeps the profile\'s own notes and rating', () async {
      final block = await readOnly.refuse(
        WriteCheck(
          kind: ChangeKind.update,
          id: 's1',
          ownerId: kDiverA,
          values: const {'notes': 'Mine', 'rating': 5.0},
          document: document,
        ),
      );

      expect(block, isNull);
    });
  });

  // A shared library site is shared by its library, even for a profile
  // that may edit it.
  test('a library site refuses is_shared for an editor too', () async {
    final editor = SiteWrites(RecordRepositories(), stamper: _EditorStamper());

    final block = await editor.refuse(
      const WriteCheck(
        kind: ChangeKind.update,
        id: 's1',
        ownerId: kDiverA,
        values: {'is_shared': true},
        document: {'shared_library_id': 'lib-1'},
      ),
    );

    expect(block?.reason, BlockReason.notPermitted);
  });
}
