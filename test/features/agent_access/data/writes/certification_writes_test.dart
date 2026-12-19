import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Certification cards, as the certification edit page keeps them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> make(String entity, Map<String, Object?> values) async =>
      (await h.run([createOp(entity, values)])).created.single.id;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test(
    'a certification is created, edited and deleted with its currency listed',
    () async {
      final plan = await h.preview([
        createOp('certifications', {
          'level': 'openWater',
          'card_number': ' 123 ',
          'issue_date': '2020-05-01',
        }),
      ]);
      expect(plan.items.single.fields['agency']!.newValue, 'padi');
      final id = (await h.apply(plan)).created.single.id;
      final card = (await h.one('certifications', id))!;
      expect(card['diver_id'], kDiverA);
      expect([card['card_number'], card['issue_date']], ['123', '2020-05-01']);

      await h.run([
        updateOp('certifications', id, {
          'name': 'My OW',
          'card_number': '',
          'expiry_date': '2030-01-01',
        }),
      ]);
      final edited = (await h.one('certifications', id))!;
      expect(edited['name'], 'My OW');
      expect(edited['card_number'], isNull);

      await make('currency_events', {
        'certification_id': id,
        'event_date': '2024-01-10',
      });
      await make('currency_prefs', {
        'certification_id': id,
        'rule_id': 'padi_reactivate',
        'muted': true,
      });
      final drop = await h.preview([deleteOp('certifications', id)]);
      expect(drop.items.single.reach.parts, {
        'certification_currency_events': 1,
        'certification_currency_prefs': 1,
      });
      await h.apply(drop);
      expect(await h.one('certifications', id), isNull);
    },
  );

  test('an agent archives and restores a card (#5601)', () async {
    final id = await make('certifications', {'level': 'openWater'});
    expect((await h.one('certifications', id))!['is_archived'], false);

    await h.run([
      updateOp('certifications', id, {'is_archived': true}),
    ]);
    expect((await h.one('certifications', id))!['is_archived'], true);

    // An unrelated edit keeps the flag.
    await h.run([
      updateOp('certifications', id, {'notes': 'Kept as a record'}),
    ]);
    final kept = (await h.one('certifications', id))!;
    expect([kept['notes'], kept['is_archived']], ['Kept as a record', true]);

    await h.run([
      updateOp('certifications', id, {'is_archived': false}),
    ]);
    expect((await h.one('certifications', id))!['is_archived'], false);
  });

  test('a certification with neither title nor level is refused', () async {
    final plan = await h.preview([
      createOp('certifications', {'name': '  '}),
      createOp('certifications', {'name': 'Nitrox', 'agency': 'nobody'}),
      createOp('certifications', {
        'level': 'openWater',
        'issue_date': '1949-12-31',
      }),
    ]);

    expect(plan.items[0].block!.reason, BlockReason.missingField);
    expect(plan.items[1].block!.reason, BlockReason.invalidValue);
    expect(plan.items[2].block!.reason, BlockReason.invalidValue);
  });

  test('an instructor copies the buddy\'s name', () async {
    final buddy = await make('buddies', {'name': 'Rui'});
    await make('certifications', {
      'buddy_id': buddy,
      'level': 'instructor',
      'card_number': 'I-77',
    });

    final plan = await h.preview([
      createOp('certifications', {
        'level': 'openWater',
        'instructor_id': buddy,
      }),
    ]);
    final fields = plan.items.single.fields;
    expect(fields['instructor_name']!.newValue, 'Rui');
    expect(fields['instructor_number']!.newValue, 'I-77');
    expect(fields['instructor_name']!.indirect, isTrue);
    final id = (await h.apply(plan)).created.single.id;

    final card = (await h.one('certifications', id))!;
    expect([card['instructor_id'], card['instructor_name']], [buddy, 'Rui']);
  });

  test('a buddy\'s card belongs to the buddy, never the diver too', () async {
    final buddy = await make('buddies', {'name': 'Rui'});
    final id = await make('certifications', {
      'buddy_id': buddy,
      'level': 'openWater',
    });

    final card = (await h.one('certifications', id))!;
    expect([card['diver_id'], card['buddy_id']], [null, buddy]);
    final plan = await h.preview([
      updateOp('certifications', id, {'notes': 'Checked'}),
    ]);
    expect(plan.items.single.block, isNull);
    expect(plan.items.single.diverId, kDiverA);
  });
  group('credential_card_numbers (issue #5734)', () {
    Future<String> dualCard() async {
      final id = await make('certifications', {
        'agency': 'ffessm',
        'level': 'ffessmN1',
        'card_number': 'FF-1',
      });
      await db.customStatement(
        'UPDATE certifications SET additional_credentials = '
        '\'[{"agency":"cmas","level":"cmas1StarDiver"}]\' '
        "WHERE id = '$id'",
      );
      return id;
    }

    test('an agent reads and writes an extra credential number', () async {
      final id = await dualCard();
      expect(
        (await h.one('certifications', id))!['credential_card_numbers'],
        {},
      );

      await h.run([
        updateOp('certifications', id, {
          'credential_card_numbers': {'cmas': ' GER-1 '},
        }),
      ]);
      expect((await h.one('certifications', id))!['credential_card_numbers'], {
        'cmas': 'GER-1',
      });

      // Another field's edit keeps the numbers.
      await h.run([
        updateOp('certifications', id, {'notes': 'Checked'}),
      ]);
      final card = (await h.one('certifications', id))!;
      expect(card['credential_card_numbers'], {'cmas': 'GER-1'});
      expect(card['card_number'], 'FF-1');

      // The object replaces every number, so an empty one clears them.
      await h.run([
        updateOp('certifications', id, {
          'credential_card_numbers': <String, Object?>{},
        }),
      ]);
      expect(
        (await h.one('certifications', id))!['credential_card_numbers'],
        {},
      );
    });

    test('a number for an agency the card does not list is refused', () async {
      final id = await dualCard();
      // One preview per change: a set may name a record only once.
      Future<PlanBlock?> block(Object? numbers) async => (await h.preview([
        updateOp('certifications', id, {'credential_card_numbers': numbers}),
      ])).items.single.block;

      expect((await block({'ssi': 'SSI-1'}))!.reason, BlockReason.invalidValue);
      // The primary agency's number is card_number, not an extra one.
      expect(
        (await block({'ffessm': 'FF-2'}))!.reason,
        BlockReason.invalidValue,
      );
      expect(await block('GER-1'), isNotNull);
    });

    test('a new primary agency that holds an extra number is refused '
        'unless the numbers come with it', () async {
      final id = await dualCard();
      await h.run([
        updateOp('certifications', id, {
          'credential_card_numbers': {'cmas': 'GER-1'},
        }),
      ]);
      Future<PlanBlock?> block(Map<String, Object?> values) async =>
          (await h.preview([
            updateOp('certifications', id, values),
          ])).items.single.block;

      final refused = await block({
        'agency': 'cmas',
        'level': 'cmas1StarDiver',
      });
      expect(refused!.reason, BlockReason.invalidValue);
      expect(refused.detail, contains('credential_card_numbers'));

      await h.run([
        updateOp('certifications', id, {
          'agency': 'cmas',
          'level': 'cmas1StarDiver',
          'card_number': 'GER-1',
          'credential_card_numbers': <String, Object?>{},
        }),
      ]);
      final card = (await h.one('certifications', id))!;
      expect(card['card_number'], 'GER-1');
      expect(card['credential_card_numbers'], {});
    });
  });
}
