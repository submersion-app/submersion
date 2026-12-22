import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// A receiving device on an older schema sends a diver_settings payload that
/// predates v91, so it lacks `defaultShowAscentRateLine` (a NOT NULL column).
/// The fallback map in [SyncDataSerializer] must seed it, otherwise
/// `DiverSetting.fromJson` throws on the missing non-nullable bool.
void main() {
  late SyncDataSerializer serializer;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test(
    'applies a pre-v91 diver_settings payload missing the new field',
    () async {
      // FK enforcement off so a placeholder diver_id needn't reference a real
      // diver -- this row only exercises the settings serialization path.
      await db.customStatement('PRAGMA foreign_keys = OFF');

      // Seed a real settings row, then read it back in the export wire format.
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds1',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds1');
      expect(exported, isNotNull);

      // Simulate the older sender: strip the v91-era keys from the payload.
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('defaultShowAscentRateLine')
        ..remove('showAscentRateColors')
        ..remove('defaultShowPhotoMarkers');

      // Remove the local row so the upsert is a fresh insert.
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds1'))).go();

      // Must not throw on the missing non-nullable column.
      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds1'))).getSingle();
      // Both fields hydrate to the v91 defaults rather than throwing.
      expect(row.defaultShowAscentRateLine, isFalse);
      expect(row.showAscentRateColors, isFalse);
      // v96 column hydrates to its default rather than throwing.
      expect(row.defaultShowPhotoMarkers, isTrue);
    },
  );

  test(
    'applies a pre-v113 diver_settings payload missing cnsCalculationMethod',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds2',
              diverId: 'diver-2',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds2');
      expect(exported, isNotNull);

      // Simulate an older sender predating v113: strip the CNS method key.
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('cnsCalculationMethod');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds2'))).go();

      // Must not throw on the missing non-nullable TEXT column.
      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds2'))).getSingle();
      // The v113 column hydrates to its default rather than throwing.
      expect(row.cnsCalculationMethod, 'shearwater');
    },
  );

  test(
    'applies a pre-v133 diver_settings payload missing deco stop keys',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds3',
              diverId: 'diver-3',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds3');
      expect(exported, isNotNull);

      // A payload exported before v133 has neither key. Both columns are NOT
      // NULL, so an unseeded import would throw in DiverSetting.fromJson.
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('showDecoStopsOnProfile')
        ..remove('defaultDecoStopSource');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds3'))).go();

      // Must not throw on the missing non-nullable columns.
      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds3'))).getSingle();
      // The v133 columns hydrate to their defaults rather than throwing.
      expect(row.showDecoStopsOnProfile, isTrue);
      expect(row.defaultDecoStopSource, 1);
    },
  );

  test(
    'applies a pre-v135 diver_settings payload missing color accent keys',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds4',
              diverId: 'diver-4',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds4');
      expect(exported, isNotNull);

      // A payload exported before v135 has none of the accent keys. All three
      // columns are NOT NULL, so an unseeded import would throw.
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('accentNavIcons')
        ..remove('accentSectionHeaders')
        ..remove('accentListIcons');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds4'))).go();

      // Must not throw on the missing non-nullable columns.
      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds4'))).getSingle();
      // The v135 columns hydrate to their defaults rather than throwing.
      expect(row.accentNavIcons, isFalse);
      expect(row.accentSectionHeaders, isFalse);
      expect(row.accentListIcons, isFalse);
    },
  );

  test('exports the accent columns so they reach other devices', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds5',
            diverId: 'diver-5',
            createdAt: now,
            updatedAt: now,
            accentNavIcons: const Value(true),
            accentListIcons: const Value(true),
          ),
        );

    final exported = await serializer.fetchRecord('diverSettings', 'ds5');
    expect(exported, isNotNull);
    // Export goes through the generated toJson(), so a new column is only
    // carried if it is really on the table -- assert the values, not just
    // the keys, so a silently-dropped toggle fails here.
    expect(exported!['accentNavIcons'], isTrue);
    expect(exported['accentSectionHeaders'], isFalse);
    expect(exported['accentListIcons'], isTrue);
  });

  test(
    'applies a pre-v155 diver_settings payload missing the gas model key',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds6',
              diverId: 'diver-6',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds6');
      expect(exported, isNotNull);

      // A peer still on v154 exports no gasModel. The column is NOT NULL, so
      // an unseeded import would throw in DiverSetting.fromJson (issue #828).
      final legacy = Map<String, dynamic>.from(exported!)..remove('gasModel');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds6'))).go();

      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds6'))).getSingle();
      // Hydrates to the app default, so a pre-v155 peer never silently
      // switches this device's gas math.
      expect(row.gasModel, 'real');
    },
  );

  test('exports the gas model so it reaches other devices', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds7',
            diverId: 'diver-7',
            createdAt: now,
            updatedAt: now,
            gasModel: const Value('ideal'),
          ),
        );

    final exported = await serializer.fetchRecord('diverSettings', 'ds7');
    expect(exported, isNotNull);
    expect(exported!['gasModel'], 'ideal');
  });

  test(
    'applies a pre-v161 diver_settings payload missing defaultShowO2CellMv',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds8',
              diverId: 'diver-8',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds8');
      expect(exported, isNotNull);

      // A peer still on v160 exports no defaultShowO2CellMv. The column is
      // NOT NULL, so an unseeded import would throw in DiverSetting.fromJson.
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('defaultShowO2CellMv');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds8'))).go();

      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds8'))).getSingle();
      expect(row.defaultShowO2CellMv, isFalse);
    },
  );

  test('applies a pre-v366 diver_settings payload missing '
      'defaultShowCounterdiffusion', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-icd',
            diverId: 'diver-icd',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-icd');
    expect(exported, isNotNull);

    // A peer still on v363 exports no defaultShowCounterdiffusion. The
    // column is NOT NULL, so an unseeded import would throw in
    // DiverSetting.fromJson.
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('defaultShowCounterdiffusion');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-icd'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-icd'))).getSingle();
    expect(row.defaultShowCounterdiffusion, isFalse);
  });

  test('applies a pre-v370 diver_settings payload missing '
      'defaultShowBuoyancy', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-buoy',
            diverId: 'diver-buoy',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-buoy');
    expect(exported, isNotNull);

    // A peer still on v369 exports no defaultShowBuoyancy. The
    // column is NOT NULL, so an unseeded import would throw in
    // DiverSetting.fromJson.
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('defaultShowBuoyancy');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-buoy'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-buoy'))).getSingle();
    expect(row.defaultShowBuoyancy, isFalse);
  });

  test(
    'applies a pre-v163 diver_settings payload missing the estimate default',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds9',
              diverId: 'diver-9',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds9');
      expect(exported, isNotNull);

      // A peer still on v161 exports no defaultShowEstimatedTankPressure.
      // _withSchemaDefaults fills it from the column's declared default, so a
      // mixed-version sync must leave the estimate ON rather than silently
      // switching it off (issue #731).
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('defaultShowEstimatedTankPressure');

      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds9'))).go();

      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds9'))).getSingle();
      expect(row.defaultShowEstimatedTankPressure, isTrue);
    },
  );

  test(
    'applies a pre-v166 diver_settings payload missing placeNameLanguage',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-166',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds-166');
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('placeNameLanguage');
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-166'))).go();

      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-166'))).getSingle();
      expect(row.placeNameLanguage, 'en');
    },
  );

  test(
    'applies a pre-v206 diver_settings payload missing the condition toggles',
    () async {
      // A peer on v205 or older sends no conditionEngineEnabled (a NOT NULL
      // bool) and no conditionDisabledRules. The engine is on by default,
      // so that is what the row must hydrate to.
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-206',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds-206');
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('conditionEngineEnabled')
        ..remove('conditionDisabledRules');
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-206'))).go();

      await serializer.upsertRecord('diverSettings', legacy);
      // The batch path seeds the same defaults.
      await serializer.upsertRecords('diverSettings', [
        {...legacy, 'id': 'ds-206b'},
      ]);

      for (final id in ['ds-206', 'ds-206b']) {
        final row = await (db.select(
          db.diverSettings,
        )..where((t) => t.id.equals(id))).getSingle();
        expect(row.conditionEngineEnabled, isTrue, reason: id);
        expect(row.conditionDisabledRules, isNull, reason: id);
      }
    },
  );

  test(
    'applies a pre-v211 diver_settings payload missing autoTagImports',
    () async {
      // A peer on v210 or older sends no autoTagImports (a NOT NULL bool).
      // Auto-tagging is on by default (issue #998), so that is what the row
      // must hydrate to, on both the single and the batch path.
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-211',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds-211');
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('autoTagImports');
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-211'))).go();

      await serializer.upsertRecord('diverSettings', legacy);
      await serializer.upsertRecords('diverSettings', [
        {...legacy, 'id': 'ds-211b'},
      ]);

      for (final id in ['ds-211', 'ds-211b']) {
        final row = await (db.select(
          db.diverSettings,
        )..where((t) => t.id.equals(id))).getSingle();
        expect(row.autoTagImports, isTrue, reason: id);
      }
    },
  );

  test(
    'exports a disabled autoTagImports so it reaches other devices',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-211c',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
              autoTagImports: const Value(false),
            ),
          );

      final exported = await serializer.fetchRecord('diverSettings', 'ds-211c');
      // The value, not just the key: a dropped or defaulted opt-out would
      // re-enable auto-tagging on every other device.
      expect(exported!['autoTagImports'], isFalse);
    },
  );

  test(
    'applies a pre-v231 diver_settings payload missing the CCR ppO2 limits',
    () async {
      // No hand-written seed covers these (issue #2342): the Drift column
      // defaults fill them through _withSchemaDefaults.
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-228',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds-228');
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('ccrSetpointLow')
        ..remove('ccrSetpointHigh')
        ..remove('ccrDiluentModPpO2');
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-228'))).go();

      await serializer.upsertRecord('diverSettings', legacy);

      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-228'))).getSingle();
      expect(row.ccrSetpointLow, 0.7);
      expect(row.ccrSetpointHigh, 1.3);
      expect(row.ccrDiluentModPpO2, 1.6);
    },
  );

  test(
    'applies a pre-v237 diver_settings payload missing the dive figure switch',
    () async {
      // No hand-written seed covers it (issue #2326): the Drift column
      // default fills it through _withSchemaDefaults, so it lands on, on
      // both the single and the batch path.
      await db.customStatement('PRAGMA foreign_keys = OFF');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diverSettings)
          .insert(
            DiverSettingsCompanion.insert(
              id: 'ds-236',
              diverId: 'diver-1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final exported = await serializer.fetchRecord('diverSettings', 'ds-236');
      final legacy = Map<String, dynamic>.from(exported!)
        ..remove('showDiveFigure');
      await (db.delete(
        db.diverSettings,
      )..where((t) => t.id.equals('ds-236'))).go();

      await serializer.upsertRecord('diverSettings', legacy);
      await serializer.upsertRecords('diverSettings', [
        {...legacy, 'id': 'ds-236b'},
      ]);

      for (final id in ['ds-236', 'ds-236b']) {
        final row = await (db.select(
          db.diverSettings,
        )..where((t) => t.id.equals(id))).getSingle();
        expect(row.showDiveFigure, isTrue, reason: id);
      }
    },
  );

  test('applies a pre-v379 diver_settings payload missing the Avelo line '
      'defaults', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-avelo',
            diverId: 'diver-avelo',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-avelo');
    expect(exported, isNotNull);

    // A peer still on v378 exports none of them. The columns are NOT NULL,
    // so an unseeded import would throw in DiverSetting.fromJson (#4664).
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('defaultShowAveloBuoyancy')
      ..remove('defaultShowAveloGasRemaining')
      ..remove('defaultShowComputerRmv');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-avelo'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-avelo'))).getSingle();
    expect(row.defaultShowAveloBuoyancy, isFalse);
    expect(row.defaultShowAveloGasRemaining, isFalse);
    expect(row.defaultShowComputerRmv, isFalse);
  });

  test('applies a pre-v415 diver_settings payload missing the map overlay '
      'switches', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-overlays',
            diverId: 'diver-overlays',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord(
      'diverSettings',
      'ds-overlays',
    );
    expect(exported, isNotNull);

    // A peer below v415 exports neither switch. Both columns are NOT NULL;
    // the schema-defaults pass must fill them from their Drift defaults
    // (#5356).
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('mapSeamarks')
      ..remove('mapNoaaCharts');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-overlays'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-overlays'))).getSingle();
    expect(row.mapSeamarks, isFalse);
    expect(row.mapNoaaCharts, isFalse);
  });

  test('applies a pre-v410 diver_settings payload missing the deco zone '
      'default', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-decozone',
            diverId: 'diver-decozone',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord(
      'diverSettings',
      'ds-decozone',
    );
    expect(exported, isNotNull);

    // A peer still on v409 exports neither. The visibility column is NOT
    // NULL; the schema-defaults pass must fill it from its Drift default, or
    // DiverSetting.fromJson would throw (#5275).
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('defaultShowDecoZone')
      ..remove('profileColorDecoZone');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-decozone'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-decozone'))).getSingle();
    expect(row.defaultShowDecoZone, isFalse);
    expect(row.profileColorDecoZone, isNull);
  });

  test('applies a pre-v406 diver_settings payload missing the trim line '
      'default', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-trim',
            diverId: 'diver-trim',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-trim');
    expect(exported, isNotNull);

    // A peer still on v405 exports neither. The visibility column is NOT
    // NULL; the schema-defaults pass must fill it from its Drift default, or
    // DiverSetting.fromJson would throw (#5098).
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('defaultShowTrim')
      ..remove('profileColorTrim');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-trim'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-trim'))).getSingle();
    expect(row.defaultShowTrim, isFalse);
    expect(row.profileColorTrim, isNull);
  });

  test('applies a pre-v387 diver_settings payload missing the CCR setpoint '
      'switch depth', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-switch',
            diverId: 'diver-switch',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-switch');
    expect(exported, isNotNull);

    // A peer still on v386 exports no switch depth. The column is NOT NULL;
    // the serializer's schema-default fill supplies its 10 m default, so
    // the import does not throw in DiverSetting.fromJson (#3793).
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('ccrSetpointSwitchDepth');

    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-switch'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-switch'))).getSingle();
    expect(row.ccrSetpointSwitchDepth, 10.0);
  });
}
