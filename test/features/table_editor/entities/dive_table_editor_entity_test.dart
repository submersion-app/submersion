import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart'
    show EquipmentType, ExposureProtection, WaterType, WeightType;
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart'
    as domain;
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/table_editor/domain/table_draft.dart';
import 'package:submersion/features/table_editor/domain/table_editor_column.dart';
import 'package:submersion/features/table_editor/entities/dive_table_editor_entity.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../helpers/test_database.dart';

/// The dive tab's descriptor (#3422): which columns edit, how a cell's text
/// becomes a stored value, and how a dive's drafts reach the bulk service.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;
  late BulkDiveEditService bulk;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    diveRepo = DiveRepository();
    bulk = BulkDiveEditService(
      diveRepo,
      BuddyRepository(),
      SpeciesRepository(),
    );
  });

  tearDown(() async => tearDownTestDatabase());

  Future<void> seed(String id, {double? visibilityMeters}) =>
      diveRepo.createDive(
        domain.Dive(
          id: id,
          dateTime: DateTime(2026, 1, 1),
          notes: '',
          visibilityMeters: visibilityMeters,
        ),
      );

  domain.DiveWeight weight(double kg, {WeightType type = WeightType.belt}) =>
      domain.DiveWeight(id: '', diveId: '', weightType: type, amountKg: kg);

  Future<void> insertSite(
    String id, {
    String? waterType,
    double? altitude,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: Value(id),
            name: Value('Site $id'),
            waterType: Value(waterType),
            altitude: Value(altitude),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<DiveTableEditorEntity> entity() async {
    return DiveTableEditorEntity(
      diveRepo: diveRepo,
      bulk: bulk,
      sites: const [ChoiceOption('s1', 'Site s1')],
      centers: const [],
      trips: const [],
      defaultWeightType:
          await diveRepo.latestWeightType(null) ?? WeightType.belt,
    );
  }

  TableDraft draft(
    String id,
    DiveField field,
    Object? original,
    Object? value,
  ) => TableDraft(
    entityId: id,
    fieldName: field.name,
    original: original,
    value: value,
  );

  Future<Map<String, domain.Dive>> rows() async => {
    for (final d in await diveRepo.getDivesByIdsWithoutSamples(['d1', 'd2']))
      d.id: d,
  };

  test('weight column is read-only on a dive with two rows', () async {
    await seed('d1');
    await seed('d2');
    await diveRepo.bulkAddWeights(['d1'], [weight(3), weight(4)]);
    final e = await entity();
    final r = await rows();
    final column = e.columnFor(DiveField.totalWeight)!;

    expect(column.isEditable(r['d1']!), isFalse);
    expect(column.readOnlyReason(r['d1']!, AppLocalizationsEn()), isNotNull);
    expect(column.isEditable(r['d2']!), isTrue);
  });

  // The cell shows the dive's total, which adds the lead carried as weights
  // gear; typing that total into the one row would count the gear twice
  // (#4442).
  test(
    'weight column is read-only on a dive that carries lead as gear',
    () async {
      final e = await entity();
      final column = e.columnFor(DiveField.totalWeight)!;
      final l10n = AppLocalizationsEn();
      const plate = EquipmentItem(
        id: 'plate',
        name: 'Weighted backplate',
        type: EquipmentType.weights,
        attributes: [
          EquipmentAttribute(
            id: 'plate-dry',
            equipmentId: 'plate',
            key: EquipmentAttrKeys.dryWeightKg,
            valueNum: 2.5,
          ),
        ],
      );
      // Weights gear that declares no mass carries no lead.
      const vest = EquipmentItem(
        id: 'vest',
        name: 'Weight vest',
        type: EquipmentType.weights,
      );
      final belt = domain.Dive(
        id: 'd1',
        dateTime: DateTime(2026, 1, 1),
        weights: [weight(4.5)],
      );
      final carried = belt.copyWith(gear: looseGear([plate]));
      final massless = belt.copyWith(gear: looseGear([vest]));

      expect(column.isEditable(carried), isFalse);
      expect(column.readOnlyReason(carried, l10n), l10n.tableEditor_weightGear);
      expect(column.isEditable(massless), isTrue);
      expect(column.readOnlyReason(massless, l10n), isNull);
      expect(column.isEditable(belt), isTrue);
    },
  );

  test('save writes one dive\'s visibility and weight and leaves the other '
      'dive alone', () async {
    await seed('d1', visibilityMeters: 10);
    await seed('d2', visibilityMeters: 20);
    final e = await entity();
    final r = await rows();

    await e.save({
      'd1': [
        draft('d1', DiveField.visibility, 10.0, 15.0),
        draft('d1', DiveField.totalWeight, null, 6.0),
      ],
    }, r);

    final after = await rows();
    expect(after['d1']!.visibilityMeters, 15);
    expect(after['d1']!.weights.single.amountKg, 6);
    expect(after['d2']!.visibilityMeters, 20);
    expect(after['d2']!.weights, isEmpty);
  });

  // Issue #5040: the site's water type is read through, not copied.
  test(
    'save sets a site through SiteOp so the water type is read from it',
    () async {
      await seed('d1');
      await seed('d2');
      await insertSite('s1', waterType: 'salt');
      final e = await entity();
      final r = await rows();

      await e.save({
        'd1': [draft('d1', DiveField.siteName, null, 's1')],
      }, r);

      final row = await (db.select(
        db.dives,
      )..where((t) => t.id.equals('d1'))).getSingle();
      expect(row.siteId, 's1');
      expect(row.waterType, isNull);
      expect((await rows())['d1']!.effectiveWaterType, WaterType.salt);
    },
  );

  // Issue #5578: the weather conditions column reads and writes the set.
  test('the weather conditions column reads and saves the set', () async {
    await seed('d1');
    await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
      const DivesCompanion(weatherConditions: Value('["storm","fog"]')),
    );
    final e = await entity();
    final r = await rows();
    final column = e.columnFor(DiveField.weatherConditions)!;
    expect(column.valueOf(r['d1']!), ['fog', 'storm']);

    await e.save({
      'd1': [
        draft('d1', DiveField.weatherConditions, ['fog', 'storm'], ['haze']),
      ],
    }, r);

    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('d1'))).getSingle();
    expect(row.weatherConditions, '["haze"]');
  });

  // Issue #5683: a sky changed in the table drops the forecast's weather
  // code on that dive, as the dive editor does, and leaves the other's.
  test('a sky change drops the weather code on that dive only', () async {
    await seed('d1');
    await seed('d2');
    await (db.update(db.dives)).write(
      const DivesCompanion(
        weatherConditions: Value('["fog"]'),
        weatherCode: Value(45),
      ),
    );
    final e = await entity();
    final r = await rows();
    await e.save({
      'd1': [
        draft('d1', DiveField.weatherConditions, ['fog'], <String>[]),
      ],
      'd2': [draft('d2', DiveField.humidity, null, 80.0)],
    }, r);

    final after = {
      for (final row in await db.select(db.dives).get()) row.id: row,
    };
    expect(after['d1']!.weatherConditions, isNull);
    expect(after['d1']!.weatherCode, isNull);
    expect(after['d2']!.weatherCode, 45);
  });

  // Issue #5040: a dive with none of its own shows its site's, as every
  // other reader of the dive does.
  test("altitude and water type columns read the site's", () async {
    await seed('d1');
    await seed('d2');
    await insertSite('s1', waterType: 'fresh', altitude: 450);
    await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
      const DivesCompanion(siteId: Value('s1')),
    );
    final e = await entity();
    final r = await rows();

    expect(e.columnFor(DiveField.altitude)!.valueOf(r['d1']!), 450.0);
    expect(e.columnFor(DiveField.waterType)!.valueOf(r['d1']!), 'fresh');
    expect(e.columnFor(DiveField.altitude)!.valueOf(r['d2']!), isNull);
  });

  test('new weight row takes the latest logged type, belt when none', () async {
    await seed('d1');
    await seed('d2');
    await diveRepo.bulkAddWeights(
      ['d2'],
      [weight(2, type: WeightType.integrated)],
    );
    final e = await entity();
    final r = await rows();

    await e.save({
      'd1': [draft('d1', DiveField.totalWeight, null, 5.0)],
    }, r);

    final after = await rows();
    expect(after['d1']!.weights.single.weightType, WeightType.integrated);
  });

  test('reload returns fresh rows with weights filled', () async {
    await seed('d1');
    await seed('d2');
    await diveRepo.bulkAddWeights(['d1'], [weight(3)]);
    final e = await entity();

    final fresh = await e.reload(['d1', 'd2']);

    expect(fresh.map((d) => d.id), containsAll(['d1', 'd2']));
    expect(fresh.firstWhere((d) => d.id == 'd1').weights.single.amountKg, 3);
  });

  test('columns edit visibility in the diver\'s depth unit', () async {
    await seed('d1', visibilityMeters: 15);
    await seed('d2');
    final e = await entity();
    final r = await rows();
    final column = e.columnFor(DiveField.visibility)!;

    expect(column.valueOf(r['d1']!), 15.0);
    expect(column.kind, CellEditorKind.number);
    expect(e.columnFor(DiveField.maxDepth), isNull);
    expect(e.numberOf(r['d1']!), r['d1']!.diveNumber);
    expect(e.nameOf(r['d1']!), isNull);
  });

  test('surface pressure is typed in the diver\'s barometric unit', () async {
    await seed('d1');
    await seed('d2');
    final e = await entity();
    final column = e.columnFor(DiveField.surfacePressure)!;
    const metric = UnitFormatter(AppSettings());
    const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));
    final dive = (await rows())['d1']!.copyWith(surfacePressure: 1.013);

    expect(column.editText(dive, metric), '1013');
    expect(column.unitSymbol(metric), 'mbar');
    expect(
      (column.parse('1013', metric, AppLocalizationsEn()) as CellParsed).value,
      closeTo(1.013, 1e-9),
    );
    expect(column.unitSymbol(imperial), 'inHg');
    expect(
      (column.parse('29.92', imperial, AppLocalizationsEn()) as CellParsed)
          .value,
      closeTo(1.0132, 1e-3),
    );
  });

  test('the latest weight type comes from the diver\'s log, newest dive '
      'first', () async {
    Future<void> dive(String id, int day, String diver) => diveRepo.createDive(
      domain.Dive(
        id: id,
        diverId: diver,
        dateTime: DateTime(2026, 1, day),
        notes: '',
      ),
    );
    await dive('old', 1, 'me');
    await dive('new', 2, 'me');
    await dive('other', 3, 'someone else');
    await dive('bare', 4, 'me');
    expect(await diveRepo.latestWeightType('me'), isNull);

    await diveRepo.bulkAddWeights(['old'], [weight(2)]);
    await diveRepo.bulkAddWeights(
      ['new'],
      [weight(2, type: WeightType.integrated)],
    );
    await diveRepo.bulkAddWeights(
      ['other'],
      [weight(2, type: WeightType.ankleWeights)],
    );

    expect(await diveRepo.latestWeightType('me'), WeightType.integrated);
  });

  test('a scrubber duration waits for a type', () async {
    final e = await entity();
    final bare = domain.Dive(id: 'd1', dateTime: DateTime(2026), notes: '');
    final duration = draft('d1', DiveField.scrubberDuration, null, 180);
    final type = draft('d1', DiveField.scrubberType, null, 'Sofnolime');

    expect(
      e.reconcile(bare, [duration]).single.flag,
      TableDraftFlag.needsScrubberType,
    );
    expect(
      e
          .reconcile(bare, [
            duration.copyWith(flag: TableDraftFlag.needsScrubberType),
            type,
          ])
          .map((d) => d.flag),
      everyElement(isNull),
    );

    final typed = bare.copyWith(
      scrubber: const domain.ScrubberInfo(type: 'Sofnolime'),
    );
    expect(e.reconcile(typed, [duration]).single.flag, isNull);
    expect(
      e
          .reconcile(typed, [
            duration,
            draft('d1', DiveField.scrubberType, 'Sofnolime', null),
          ])
          .first
          .flag,
      TableDraftFlag.needsScrubberType,
    );
  });

  test('discarding the type sends a duration back to waiting', () async {
    final e = await entity();
    final bare = domain.Dive(id: 'd1', dateTime: DateTime(2026), notes: '');

    final left = e.afterDiscard(bare, [
      draft('d1', DiveField.scrubberDuration, null, 180),
      draft('d1', DiveField.scrubberType, null, 'Sofnolime'),
    ], DiveField.scrubberType.name);

    expect(left.single.fieldName, DiveField.scrubberDuration.name);
    expect(left.single.flag, TableDraftFlag.needsScrubberType);
  });

  group('a cleared scrubber type', () {
    final dive = domain.Dive(
      id: 'd1',
      dateTime: DateTime(2026),
      notes: '',
      scrubber: const domain.ScrubberInfo(type: 'Sofnolime', ratedMinutes: 180),
    );

    test('takes the duration with it, as a draft the sheet shows', () async {
      final e = await entity();
      final cleared = draft('d1', DiveField.scrubberType, 'Sofnolime', null);

      expect(e.reconcile(dive, [cleared]).map((d) => (d.fieldName, d.value)), [
        (DiveField.scrubberType.name, null),
        (DiveField.scrubberDuration.name, null),
      ]);
      expect(e.reconcile(dive, [cleared]).last.original, 180);
    });

    test('has nothing to take from a scrubber with no duration', () async {
      final e = await entity();
      final typed = dive.copyWith(
        scrubber: const domain.ScrubberInfo(type: 'Sofnolime'),
      );

      expect(
        e.reconcile(typed, [
          draft('d1', DiveField.scrubberType, 'Sofnolime', null),
        ]),
        hasLength(1),
      );
    });

    test('discarded, brings the duration back with it', () async {
      final e = await entity();

      final left = e.afterDiscard(dive, [
        draft('d1', DiveField.scrubberType, 'Sofnolime', null),
        draft('d1', DiveField.scrubberDuration, 180, null),
      ], DiveField.scrubberType.name);

      expect(left, isEmpty);
    });

    test('keeps the duration cleared while it stands', () async {
      final e = await entity();

      final left = e.afterDiscard(dive, [
        draft('d1', DiveField.scrubberType, 'Sofnolime', null),
        draft('d1', DiveField.scrubberDuration, 180, null),
      ], DiveField.scrubberDuration.name);

      expect(left.map((d) => d.fieldName), [
        DiveField.scrubberType.name,
        DiveField.scrubberDuration.name,
      ]);
    });

    test('typed back, gives the duration back too', () async {
      final e = await entity();

      for (final type in ['Sofnolime', 'Divesorb']) {
        final kept = e.reconcile(dive, [
          draft('d1', DiveField.scrubberType, 'Sofnolime', type),
          draft('d1', DiveField.scrubberDuration, 180, null),
        ]);

        expect(kept.last.value, 180, reason: type);
        expect(kept.last.isUnchanged, isTrue, reason: type);
      }
    });

    test('typed back, leaves a duration the diver blanked', () async {
      final e = await entity();
      final blanked = draft(
        'd1',
        DiveField.scrubberDuration,
        180,
        null,
      ).copyWith(rawText: '');

      final kept = e.reconcile(dive, [
        draft('d1', DiveField.scrubberType, 'Sofnolime', 'Divesorb'),
        blanked,
      ]);

      expect(kept.last, blanked);
    });

    test('a retype discarded leaves a duration the diver cleared', () async {
      final e = await entity();

      final left = e.afterDiscard(dive, [
        draft('d1', DiveField.scrubberType, 'Sofnolime', 'Divesorb'),
        draft('d1', DiveField.scrubberDuration, 180, null),
      ], DiveField.scrubberType.name);

      expect(left.single.fieldName, DiveField.scrubberDuration.name);
    });
  });

  test('clearing a scrubber type clears its duration too', () async {
    final e = await entity();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime(2026),
        notes: '',
        scrubber: const domain.ScrubberInfo(
          type: 'Sofnolime',
          ratedMinutes: 180,
        ),
      ),
    );

    await e.save({
      'd1': [draft('d1', DiveField.scrubberType, 'Sofnolime', null)],
    }, const {});

    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('d1'))).getSingle();
    expect(row.scrubberType, isNull);
    expect(row.scrubberDurationMinutes, isNull);
  });

  test('a dive always has a mode, so a blank one is refused', () async {
    final e = await entity();
    const units = UnitFormatter(AppSettings());
    final l10n = AppLocalizationsEn();
    final mode = e.columnFor(DiveField.diveMode)!;

    expect(mode.isRequired, isTrue);
    expect(
      mode.parse('', units, l10n),
      isA<CellRejected>().having(
        (r) => r.flag,
        'flag',
        TableDraftFlag.unknownValue,
      ),
    );
    expect((mode.parse('ccr', units, l10n) as CellParsed).value, 'ccr');

    final water = e.columnFor(DiveField.waterType)!;
    expect(water.isRequired, isFalse);
    expect((water.parse('', units, l10n) as CellParsed).value, isNull);
  });

  test('a column typed in minutes says so in its header', () async {
    final e = await entity();
    const units = UnitFormatter(AppSettings());

    expect(e.columnFor(DiveField.surfaceInterval)!.unitSymbol(units), 'min');
    expect(e.columnFor(DiveField.scrubberDuration)!.unitSymbol(units), 'min');
    expect(e.columnFor(DiveField.ratingStars)!.unitSymbol(units), isNull);
  });

  test('computer model is picked from the diver\'s computers', () {
    final e = DiveTableEditorEntity(
      diveRepo: diveRepo,
      bulk: bulk,
      sites: const [],
      centers: const [],
      trips: const [],
      computers: const [ChoiceOption('Perdix', 'Perdix')],
    );
    final column = e.columnFor(DiveField.diveComputerModel)!;
    const units = UnitFormatter(AppSettings());
    final l10n = AppLocalizationsEn();

    expect(column.kind, CellEditorKind.reference);
    expect((column.parse('perdix', units, l10n) as CellParsed).value, 'Perdix');
    expect(column.parse('Nope', units, l10n), isA<CellRejected>());
  });

  test(
    'a converted number opens rounded, without its conversion tail',
    () async {
      await seed('d1', visibilityMeters: 15);
      await seed('d2');
      final e = await entity();
      final r = await rows();
      const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

      expect(
        e.columnFor(DiveField.visibility)!.editText(r['d1']!, imperial),
        '49.21',
      );
    },
  );

  test('the exposure protection column writes and clears the suit', () async {
    await seed('d1');
    await seed('d2');
    final e = await entity();
    final column = e.columnFor(DiveField.exposureProtection)!;
    const units = UnitFormatter(AppSettings());
    final l10n = AppLocalizationsEn();
    expect(column.kind, CellEditorKind.choice);
    expect(
      (column.parse('Drysuit', units, l10n) as CellParsed).value,
      'drysuit',
    );

    await e.save({
      'd1': [draft('d1', DiveField.exposureProtection, null, 'drysuit')],
    }, await rows());
    var after = await rows();
    expect(after['d1']!.exposureProtection, ExposureProtection.drysuit);
    expect(after['d2']!.exposureProtection, isNull);

    await e.save({
      'd1': [draft('d1', DiveField.exposureProtection, 'drysuit', null)],
    }, after);
    after = await rows();
    expect(after['d1']!.exposureProtection, isNull);

    // The cell reads the stored name, and the pulldown offers every suit by
    // its label.
    expect(
      column.valueOf(
        after['d1']!.copyWith(exposureProtection: ExposureProtection.shorty),
      ),
      'shorty',
    );
    expect(column.valueOf(after['d1']!), isNull);
    expect(column.choices(l10n).map((o) => o.label), [
      'None',
      'Shorty',
      'Wetsuit',
      'Semi-dry',
      'Drysuit',
    ]);
  });

  test('a suit in the gear sets the cell and locks it', () async {
    await seed('d1');
    final e = await entity();
    final column = e.columnFor(DiveField.exposureProtection)!;
    final l10n = AppLocalizationsEn();
    final d1 = (await rows())['d1']!;
    final suited = d1.copyWith(
      exposureProtection: ExposureProtection.shorty,
      gear: looseGear(const [
        EquipmentItem(id: 'ds', name: 'Dry One', type: EquipmentType.drysuit),
      ]),
    );

    expect(column.valueOf(suited), 'drysuit');
    expect(column.isEditable(suited), isFalse);
    expect(
      column.readOnlyReason(suited, l10n),
      "Set by Dry One in this dive's gear.",
    );
    expect(column.isEditable(d1), isTrue);
    expect(column.readOnlyReason(d1, l10n), isNull);
  });
}
