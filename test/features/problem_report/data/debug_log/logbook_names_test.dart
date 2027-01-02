import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/problem_report/data/debug_log/logbook_names.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';

import '../../../../helpers/test_database.dart';

final _soundsLikeName = RegExp(
  r'(name|title|label|nickname|email|phone|whatsapp|serial|address|handle'
  r'|number|agency|contact|captain|master|operator|city|region|country)s?$',
);

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> insert(String table, Map<String, Object?> values) =>
      db.customStatement(
        'INSERT INTO $table (${values.keys.join(', ')}) '
        'VALUES (${values.keys.map((_) => '?').join(', ')})',
        values.values.toList(),
      );
  const times = {'created_at': 0, 'updated_at': 0};

  test(
    'a new logbook names nothing, for the app names what it ships',
    () async {
      expect(await loadLogbookNames(db), isEmpty);
    },
  );

  test('names from every diver on the device', () async {
    await insert('divers', {
      'id': 'd1',
      'name': 'Ann Smith',
      'emergency_contact_phone': '+1 555 0100',
      ...times,
    });
    await insert('divers', {'id': 'd2', 'name': 'Bob', ...times});
    for (final diver in ['d1', 'd2']) {
      await insert('dive_sites', {
        'id': 's$diver',
        'diver_id': diver,
        'name': 'Blue Hole',
        'country': 'Egypt $diver',
        ...times,
      });
    }
    await insert('dive_centers', {
      'id': 'c',
      'name': 'Red Sea Divers',
      'affiliation_numbers': '{"PADI": "S-12345", "SSI": 67890}',
      ...times,
    });
    await insert('dives', {
      'id': 'x',
      'dive_date_time': 0,
      'buddy': 'Carl, Dora & Eve',
      ...times,
    });
    expect(
      await loadLogbookNames(db),
      unorderedEquals(<KnownName>[
        (kind: NameKind.person, text: 'Ann Smith'),
        (kind: NameKind.person, text: 'Bob'),
        (kind: NameKind.person, text: '+1 555 0100'),
        (kind: NameKind.site, text: 'Blue Hole'),
        (kind: NameKind.place, text: 'Egypt d1'),
        (kind: NameKind.place, text: 'Egypt d2'),
        (kind: NameKind.center, text: 'Red Sea Divers'),
        (kind: NameKind.center, text: 'S-12345'),
        (kind: NameKind.center, text: '67890'),
        (kind: NameKind.person, text: 'Carl'),
        (kind: NameKind.person, text: 'Dora'),
        (kind: NameKind.person, text: 'Eve'),
      ]),
    );
  });

  test('buddies written in brackets are still names', () async {
    await insert('dives', {
      'id': 'x',
      'dive_date_time': 0,
      'buddy': '[Carl], Dora',
      ...times,
    });

    expect(
      await loadLogbookNames(db),
      unorderedEquals(<KnownName>[
        (kind: NameKind.person, text: '[Carl]'),
        (kind: NameKind.person, text: 'Dora'),
      ]),
    );
  });

  test('gear and computers called by their model keep their name', () async {
    Future<void> gear(String id, String name) => insert('equipment', {
      'id': id,
      'name': name,
      'type': 'regulator',
      'brand': 'Apeks',
      'model': 'XTX50',
      ...times,
    });
    await gear('1', 'Apeks XTX50');
    await gear('2', 'xtx50');
    await gear('3', "Ann's XTX50");
    await insert('dive_computers', {
      'id': 'c1',
      'name': 'Shearwater Teric',
      'manufacturer': 'Shearwater',
      'model': 'Teric',
      'serial_number': 'A1B2C3',
      ...times,
    });
    expect(await loadLogbookNames(db), <KnownName>[
      (kind: NameKind.gear, text: "Ann's XTX50"),
      (kind: NameKind.computer, text: 'A1B2C3'),
    ]);
  });

  test('IDs made from a name', () async {
    await insert('dive_types', {
      'id': 'anns_night_dive',
      'name': "Ann's night dive",
      ...times,
    });
    expect(
      await loadLogbookNames(db),
      contains((kind: NameKind.item, text: 'anns_night_dive')),
    );
  });

  // A new column that holds a name has to go into one of the two lists.
  test('every column that sounds like a name is decided on', () async {
    final local = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(local.close);
    final columns = {
      for (final table in [...db.allTables, ...local.allTables])
        table.actualTableName: {
          for (final column in table.$columns)
            if (column.type == DriftSqlType.string) column.$name,
        },
    };
    bool isListed(String table, String column) =>
        (maskedNameColumns[table]?.containsKey(column) ?? false) ||
        (unmaskedNameColumns[table]?.contains(column) ?? false);
    expect([
      for (final MapEntry(key: table, value: names) in columns.entries)
        for (final name in names)
          if (_soundsLikeName.hasMatch(name) && !isListed(table, name))
            '$table.$name',
    ], isEmpty);
    expect([
      for (final MapEntry(key: table, value: listed) in {
        for (final table in maskedNameColumns.entries)
          table.key: table.value.keys,
      }.entries.followedBy(unmaskedNameColumns.entries))
        for (final name in listed)
          if (!(columns[table]?.contains(name) ?? false)) '$table.$name',
    ], isEmpty);
  });
}
