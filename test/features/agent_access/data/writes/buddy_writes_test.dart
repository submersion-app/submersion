import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/documents/dive_document.dart';
import 'package:submersion/features/agent_access/data/writes/families/buddy_writes.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

void main() {
  late AppDatabase db;
  late RecordHarness h;
  late BuddyWrites writes;

  setUp(() async {
    db = await setUpTestDatabase();
    h = RecordHarness(db);
    await seedTwoDivers(db);
    writes = BuddyWrites(RecordRepositories());
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion.insert(
            id: 'b1',
            name: 'Anna',
            createdAt: kSeedTime,
            updatedAt: kSeedTime,
            diverId: const Value(kDiverA),
            email: const Value('anna@example.com'),
            phone: const Value('+1 555'),
          ),
        );
  });

  tearDown(() => tearDownTestDatabase());

  test('update writes only the named columns', () async {
    await writes.update(
      'b1',
      kDiverA,
      const RecordUpdate(values: {'name': 'Ana'}),
    );

    final doc = (await h.one('buddies', 'b1'))!;
    expect(doc['name'], 'Ana');
    expect(doc['email'], 'anna@example.com');
  });

  test('null clears a nullable column', () async {
    await writes.update(
      'b1',
      kDiverA,
      const RecordUpdate(values: {'email': null}),
    );

    final doc = (await h.one('buddies', 'b1'))!;
    expect(doc['email'], isNull);
    expect(doc['phone'], '+1 555');
  });

  test('every codec key has a column', () async {
    const samples = <String, Object?>{
      'name': 'Ana',
      'email': 'ana@example.com',
      'phone': '+1 777',
      'country': 'Malta',
      'social_handle': '@ana',
      'name_suffix': 'Egypt',
      'notes': 'Rescue diver',
      'is_favorite': true,
      'excluded_from_rankings': true,
    };
    expect(samples.keys.toSet(), writes.fields.keys.toSet());

    await writes.update('b1', kDiverA, const RecordUpdate(values: samples));

    final doc = (await h.one('buddies', 'b1'))!;
    for (final MapEntry(:key, :value) in samples.entries) {
      expect(doc[key], value, reason: key);
    }
  });

  test('create returns an id the record reads back under', () async {
    final id = await writes.create(kDiverB, {'name': 'Rui', 'phone': '+1 999'});

    final doc = (await h.one('buddies', id, diverId: kDiverB))!;
    expect(doc['diver_id'], kDiverB);
    expect(doc['name'], 'Rui');
    expect(doc['phone'], '+1 999');
  });

  test('delete removes the row', () async {
    await writes.delete('b1', kDiverA);

    expect(await h.one('buddies', 'b1'), isNull);
  });

  group('name suffix (issue #5795)', () {
    test('create stores the suffix apart from the name', () async {
      final id = await writes.create(kDiverB, {
        'name': 'Test Buddy',
        'name_suffix': 'Egypt',
      });

      final doc = (await h.one('buddies', id, diverId: kDiverB))!;
      expect(doc['name'], 'Test Buddy');
      expect(doc['name_suffix'], 'Egypt');
    });

    test('null clears the suffix', () async {
      await writes.update(
        'b1',
        kDiverA,
        const RecordUpdate(values: {'name_suffix': 'Egypt'}),
      );
      await writes.update(
        'b1',
        kDiverA,
        const RecordUpdate(values: {'name_suffix': null}),
      );

      expect((await h.one('buddies', 'b1'))!['name_suffix'], isNull);
    });

    test('a suffix over 60 characters is refused', () {
      final codec = writes.fields['name_suffix']!;
      expect(codec.parse('x' * 60), 'x' * 60);
      expect(() => codec.parse('x' * 61), throwsA(isA<FieldRefusal>()));
    });

    test('a dive\'s buddy entry carries the suffix', () {
      final entry = diveBuddyDocument(
        domain.BuddyWithRole(
          buddy: domain.Buddy(
            id: 'b1',
            name: 'Test Buddy',
            nameSuffix: 'Egypt',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
          roles: [DiveRole.builtInBuddy()],
        ),
      );
      expect(entry['name'], 'Test Buddy');
      expect(entry['name_suffix'], 'Egypt');
    });
  });

  group('country (issue #4457)', () {
    test('create stores the country and the code read from it', () async {
      final id = await writes.create(kDiverB, {
        'name': 'Rui',
        'country': 'Portugal',
      });

      final doc = (await h.one('buddies', id, diverId: kDiverB))!;
      expect(doc['country'], 'Portugal');
      expect(doc['country_code'], 'PT');
    });

    test('an update that sets the country derives the code', () async {
      await writes.update(
        'b1',
        kDiverA,
        const RecordUpdate(values: {'country': 'Italy'}),
      );

      final doc = (await h.one('buddies', 'b1'))!;
      expect(doc['country'], 'Italy');
      expect(doc['country_code'], 'IT');
    });

    test('clearing the country clears the code', () async {
      await writes.update(
        'b1',
        kDiverA,
        const RecordUpdate(values: {'country': 'Italy'}),
      );
      await writes.update(
        'b1',
        kDiverA,
        const RecordUpdate(values: {'country': null}),
      );

      final doc = (await h.one('buddies', 'b1'))!;
      expect(doc['country'], isNull);
      expect(doc['country_code'], isNull);
    });
  });
}
