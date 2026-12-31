import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Diver;
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/diver_target.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart'
    as ui;
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';

import '../../../../helpers/test_database.dart';
import 'wizard_import_harness.dart';

// Issue #6235: prices a file gives without a currency are imported in the
// one the review step shows, on a real database.
void main() {
  late AppDatabase db;
  late Diver diver;

  setUp(() async {
    db = await setUpTestDatabase();
    final now = DateTime(2026);
    diver = await DiverRepository().createDiver(
      Diver(id: '', name: 'Me', createdAt: now, updatedAt: now),
    );
  });
  tearDown(tearDownTestDatabase);

  const settings = AppSettings(defaultCurrency: 'EUR');

  const payload = ImportPayload(
    entities: {
      ui.ImportEntityType.equipment: [
        {'uddfId': 'g1', 'name': 'Regulator', 'purchasePrice': 200.0},
        {
          'uddfId': 'g2',
          'name': 'Fins',
          'purchasePrice': 90.0,
          'purchaseCurrency': 'GBP',
        },
      ],
    },
  );

  Future<List<(String, double?, String?)>> rows(
    WidgetTester tester,
    String sql,
  ) async => (await tester.runAsync(
    () async => [
      for (final row in await db.customSelect(sql).get())
        (
          row.data['name'] as String,
          (row.data['amount'] as num?)?.toDouble(),
          row.data['code'] as String?,
        ),
    ],
  ))!;

  const equipmentSql =
      'SELECT name, purchase_price AS amount, purchase_currency AS code '
      'FROM equipment ORDER BY name';
  const serviceSql =
      'SELECT e.name AS name, s.cost AS amount, s.currency AS code '
      'FROM service_records s JOIN equipment e ON e.id = s.equipment_id '
      'ORDER BY e.name';
  const courseSql =
      'SELECT name, cost AS amount, cost_currency AS code FROM courses '
      'ORDER BY name';

  testWidgets('starts with the default currency and keeps it through the '
      'duplicate check', (tester) async {
    ImportBundle? reviewed;
    await importThroughWizard(
      tester,
      payload: payload,
      diver: diver,
      settings: settings,
      onReview: (bundle) => reviewed = bundle,
    );

    expect(reviewed!.priceCurrency, 'EUR');
    expect(await rows(tester, equipmentSql), [
      ('Fins', 90.0, 'GBP'),
      ('Regulator', 200.0, 'EUR'),
    ]);
  });

  testWidgets('writes the picked currency only where the file names none, '
      'and converts nothing', (tester) async {
    await importThroughWizard(
      tester,
      payload: payload,
      diver: diver,
      settings: settings,
      adjust: (bundle) => bundle.copyWith(priceCurrency: 'CHF'),
    );

    expect(await rows(tester, equipmentSql), [
      ('Fins', 90.0, 'GBP'),
      ('Regulator', 200.0, 'CHF'),
    ]);
  });

  testWidgets('has nothing to ask when the file names its currency', (
    tester,
  ) async {
    ImportBundle? reviewed;
    await importThroughWizard(
      tester,
      payload: const ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {
              'uddfId': 'g2',
              'name': 'Fins',
              'purchasePrice': 90.0,
              'purchaseCurrency': 'GBP',
            },
          ],
        },
      ),
      diver: diver,
      settings: settings,
      onReview: (bundle) => reviewed = bundle,
    );

    expect(reviewed!.priceCurrency, isNull);
  });

  testWidgets('leaves rows without a price on the default currency', (
    tester,
  ) async {
    await importThroughWizard(
      tester,
      payload: ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: const [
            {'uddfId': 'g1', 'name': 'Regulator', 'purchasePrice': 200.0},
            {'uddfId': 'g2', 'name': 'Fins'},
            {'uddfId': 'g3', 'name': 'Mask', 'purchasePrice': 0.0},
          ],
          ui.ImportEntityType.serviceRecords: [
            {
              'equipmentRef': 'g1',
              'serviceDate': DateTime(2025, 3),
              'cost': 80.0,
            },
            {'equipmentRef': 'g2', 'serviceDate': DateTime(2025, 3)},
          ],
        },
      ),
      diver: diver,
      settings: settings,
      adjust: (bundle) => bundle.copyWith(priceCurrency: 'CHF'),
    );

    expect(await rows(tester, equipmentSql), [
      ('Fins', null, 'EUR'),
      ('Mask', 0.0, 'EUR'),
      ('Regulator', 200.0, 'CHF'),
    ]);
    expect(await rows(tester, serviceSql), [
      ('Fins', null, 'EUR'),
      ('Regulator', 80.0, 'CHF'),
    ]);
  });

  testWidgets('a sale price takes the picked currency when the file names '
      'none for the item', (tester) async {
    await importThroughWizard(
      tester,
      payload: const ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {
              'uddfId': 'g1',
              'name': 'Fins',
              'status': 'sold',
              'salePrice': 40.0,
              'purchaseCurrency': 'GBP',
            },
            {
              'uddfId': 'g2',
              'name': 'Mask',
              'status': 'sold',
              'salePrice': 20.0,
            },
            {
              'uddfId': 'g3',
              'name': 'Regulator',
              'status': 'sold',
              'salePrice': 250.0,
              'saleCurrency': 'SEK',
            },
          ],
        },
      ),
      diver: diver,
      settings: settings,
      adjust: (bundle) => bundle.copyWith(priceCurrency: 'CHF'),
    );

    expect(
      await rows(
        tester,
        'SELECT name, sale_price AS amount, sale_currency AS code '
        'FROM equipment ORDER BY name',
      ),
      [
        ('Fins', 40.0, 'GBP'),
        ('Mask', 20.0, 'CHF'),
        ('Regulator', 250.0, 'SEK'),
      ],
    );
  });

  testWidgets('a course for another profile follows that profile only where '
      'its default is the currency shown', (tester) async {
    Future<Diver> profile(String name, String currency) async {
      final created = await DiverRepository().createDiver(
        Diver(
          id: '',
          name: name,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await DiverSettingsRepository().createSettingsForDiver(
        created.id,
        settings: AppSettings(defaultCurrency: currency),
      );
      return created;
    }

    final (same, other) = (await tester.runAsync(
      () async => (await profile('Ana', 'EUR'), await profile('Ben', 'USD')),
    ))!;
    await importThroughWizard(
      tester,
      payload: ImportPayload(
        entities: {
          ui.ImportEntityType.courses: [
            for (final (name, target) in [
              ('Nitrox', diver),
              ('Rescue', same),
              ('Wreck', other),
            ])
              {
                'uddfId': name,
                'name': name,
                'agency': 'padi',
                'cost': 150.0,
                DiverTarget.itemKey: ExistingDiverTarget(target.id).targetKey,
              },
          ],
        },
      ),
      diver: diver,
      settings: settings,
    );

    expect(await rows(tester, courseSql), [
      ('Nitrox', 150.0, null),
      ('Rescue', 150.0, null),
      ('Wreck', 150.0, 'EUR'),
    ]);
  });

  group('a UDDF file without currencies', () {
    Future<ImportPayload> parse(WidgetTester tester) async =>
        (await tester.runAsync(
          () => UddfImportParser().parse(
            Uint8List.fromList(
              utf8.encode('''
<?xml version="1.0" encoding="utf-8"?>
<uddf version="3.2.1">
  <generator><name>Submersion</name></generator>
  <profiledata/>
  <applicationdata>
    <submersion>
      <equipment>
        <item id="equip_g1">
          <name>Regulator</name>
          <type>regulator</type>
          <purchaseprice>200.0</purchaseprice>
        </item>
      </equipment>
      <servicerecords>
        <record id="service_s1">
          <equipmentref>equip_g1</equipmentref>
          <servicedate>2025-03-01</servicedate>
          <cost>80.0</cost>
        </record>
      </servicerecords>
      <courses>
        <course id="course_c1">
          <name>Nitrox</name>
          <agency>padi</agency>
          <cost>150.0</cost>
        </course>
      </courses>
    </submersion>
  </applicationdata>
</uddf>'''),
            ),
          ),
        ))!;

    // A course with no currency follows the default, and Submersion's own
    // export leaves it out for exactly that reason.
    testWidgets('takes the default for gear and service, and leaves a course '
        'following it', (tester) async {
      ImportBundle? reviewed;
      await importThroughWizard(
        tester,
        payload: await parse(tester),
        diver: diver,
        settings: settings,
        onReview: (bundle) => reviewed = bundle,
      );

      expect(reviewed!.priceCurrency, 'EUR');
      expect(await rows(tester, equipmentSql), [('Regulator', 200.0, 'EUR')]);
      expect(await rows(tester, serviceSql), [('Regulator', 80.0, 'EUR')]);
      expect(await rows(tester, courseSql), [('Nitrox', 150.0, null)]);
    });

    testWidgets('takes the picked one for gear, service and courses', (
      tester,
    ) async {
      await importThroughWizard(
        tester,
        payload: await parse(tester),
        diver: diver,
        settings: settings,
        adjust: (bundle) => bundle.copyWith(priceCurrency: 'CHF'),
      );

      expect(await rows(tester, equipmentSql), [('Regulator', 200.0, 'CHF')]);
      expect(await rows(tester, serviceSql), [('Regulator', 80.0, 'CHF')]);
      expect(await rows(tester, courseSql), [('Nitrox', 150.0, 'CHF')]);
    });
  });
}
