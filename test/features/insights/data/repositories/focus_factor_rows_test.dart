import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late InsightsRepository repository;
  const scale = VisibilityScale.tropical;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });
  tearDown(() async => tearDownTestDatabase());

  Future<void> dive(
    String id, {
    int day = 1,
    bool excluded = false,
    bool planned = false,
    double? maxDepth = 20,
    int? runtime = 2700,
    int? bottomTime = 2400,
    String? diverRole,
    String? buddy,
    double? visibilityMeters,
    double? visibilityMinMeters,
    double? visibilityMaxMeters,
    double? legacyWeight = 6,
    String? waterType,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(
              DateTime.utc(2025, 3, day, 9).millisecondsSinceEpoch,
            ),
            maxDepth: Value(maxDepth),
            avgDepth: const Value(12),
            runtime: Value(runtime),
            bottomTime: Value(bottomTime),
            waterTemp: const Value(24),
            weightAmount: Value(legacyWeight),
            diverRole: Value(diverRole),
            buddy: Value(buddy),
            visibilityMeters: Value(visibilityMeters),
            visibilityMinMeters: Value(visibilityMinMeters),
            visibilityMaxMeters: Value(visibilityMaxMeters),
            waterType: Value(waterType),
            excludedFromStats: Value(excluded),
            isPlanned: Value(planned),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> tank(
    String diveId,
    int order,
    double volume,
    double o2, [
    double he = 0,
  ]) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value('t-$diveId-$order'),
          diveId: Value(diveId),
          volume: Value(volume),
          o2Percent: Value(o2),
          hePercent: Value(he),
          tankOrder: Value(order),
        ),
      );

  test('excluded and planned dives are out of scope', () async {
    await dive('in');
    await dive('out', excluded: true);
    await dive('plan', planned: true);
    final result = await repository.getFocusFactorRows(
      visibilityScales: const VisibilityScales.uniform(scale),
    );
    expect(result.map((r) => r.diveId), ['in']);
  });

  test('duration is the measured runtime, never a bottom time', () async {
    await dive('rt', runtime: 3000, bottomTime: 2400);
    await dive('bt', day: 2, runtime: null, bottomTime: 1800);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['rt']!.durationMinutes, 50);
    expect(byId['bt']!.durationMinutes, isNull);
  });

  test('gas class and first tank follow the tanks', () async {
    await dive('air');
    await tank('air', 0, 11.1, 21);
    await dive('nx', day: 2);
    await tank('nx', 1, 7, 50);
    await tank('nx', 0, 12, 32);
    await dive('tx', day: 3);
    await tank('tx', 0, 24, 18, 45);
    await dive('none', day: 4);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['air']!.gasClass, 'air');
    expect(byId['nx']!.gasClass, 'nitrox');
    expect(byId['nx']!.firstTankVolume, 12);
    expect(byId['tx']!.gasClass, 'trimix');
    expect(byId['none']!.gasClass, isNull);
    expect(byId['none']!.firstTankVolume, isNull);
  });

  test('solo and buddy follow the social page rules', () async {
    await dive('solo', diverRole: DiveRole.soloId);
    await dive('buddy', day: 2, buddy: 'Sam Lee');
    await dive('unknown', day: 3);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['solo']!.buddyKey, 'solo');
    expect(byId['buddy']!.buddyKey, 'buddy');
    expect(byId['unknown']!.buddyKey, isNull);
  });

  test('visibility uses the diver scale bands', () async {
    await dive('clear', visibilityMeters: 40);
    await dive('none', day: 2);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['clear']!.visibilityKey, 'excellent');
    expect(byId['none']!.visibilityKey, isNull);
  });

  test('a range dive gets its band, or range_spanning (issue #3226)', () async {
    await dive('fits', visibilityMinMeters: 6, visibilityMaxMeters: 12);
    await dive('spans', day: 2, visibilityMinMeters: 1, visibilityMaxMeters: 8);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(
          VisibilityScale.coldWater,
        ),
      ))
        r.diveId: r,
    };
    expect(byId['fits']!.visibilityKey, 'good');
    expect(byId['spans']!.visibilityKey, 'range_spanning');
  });

  test('suits classify as drysuit or wetsuit type (issue #4490)', () async {
    final equipment = EquipmentRepository();
    final dives = DiveRepository();
    Future<EquipmentItem> wetsuit(String id, {double? mm, String? style}) =>
        equipment.createEquipment(
          EquipmentItem(
            id: id,
            name: 'Wetsuit $id',
            type: EquipmentType.wetsuit,
            attributes: [
              if (mm != null)
                EquipmentAttribute.curated(
                  equipmentId: id,
                  key: 'thickness_mm',
                  valueText: '$mm',
                  valueNum: mm,
                ),
              if (style != null)
                EquipmentAttribute.curated(
                  equipmentId: id,
                  key: 'suit_style',
                  valueText: style,
                ),
            ],
          ),
        );
    final full5 = await wetsuit('w5', mm: 5, style: 'full');
    final shorty3 = await wetsuit('w3', mm: 3, style: 'shorty');
    final half = await wetsuit('w6.5', mm: 6.5);
    final styleOnly = await wetsuit('ws', style: 'semi_dry');
    final dry = await equipment.createEquipment(
      const EquipmentItem(id: 'dry', name: 'Dry', type: EquipmentType.drysuit),
    );
    final bare = await wetsuit('w?');
    Future<void> dive(
      String id,
      int day, [
      List<EquipmentItem> gear = const [],
    ]) => dives.createDive(
      domain.Dive(
        id: id,
        dateTime: DateTime(2025, 3, day),
        gear: looseGear(gear),
      ),
    );
    await dive('wet', 1, [full5]);
    await dive('dry', 2, [dry, full5]);
    await dive('bare', 3, [bare]);
    await dive('nosuit', 4);
    // Two wetsuits on one dive: the thicker one names it.
    await dive('two', 5, [shorty3, full5]);
    await dive('half', 6, [half]);
    await dive('styleOnly', 7, [styleOnly, bare]);
    // The warmest kind names it before thickness: a semi-dry beats a
    // thicker full suit.
    await dive('warmest', 8, [full5, styleOnly]);
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['wet']!.suitKey, 'wetsuit:5:full');
    expect(byId['dry']!.suitKey, 'drysuit');
    expect(byId['bare']!.suitKey, 'wetsuit::');
    expect(byId['nosuit']!.suitKey, isNull);
    expect(byId['two']!.suitKey, 'wetsuit:5:full');
    expect(byId['half']!.suitKey, 'wetsuit:6.5:');
    expect(byId['styleOnly']!.suitKey, 'wetsuit::semi_dry');
    expect(byId['warmest']!.suitKey, 'wetsuit::semi_dry');
  });

  test(
    'a dive with no suit in its gear takes its recorded protection (#5144)',
    () async {
      final equipment = EquipmentRepository();
      final dives = DiveRepository();
      final dry = await equipment.createEquipment(
        const EquipmentItem(
          id: 'dry',
          name: 'Dry',
          type: EquipmentType.drysuit,
        ),
      );
      Future<void> dive(
        String id,
        int day,
        ExposureProtection? protection, [
        List<EquipmentItem> gear = const [],
      ]) => dives.createDive(
        domain.Dive(
          id: id,
          dateTime: DateTime(2025, 4, day),
          exposureProtection: protection,
          gear: looseGear(gear),
        ),
      );
      await dive('none', 1, ExposureProtection.none);
      await dive('shorty', 2, ExposureProtection.shorty);
      await dive('wetsuit', 3, ExposureProtection.wetsuit);
      await dive('semiDry', 4, ExposureProtection.semiDry);
      await dive('drysuit', 5, ExposureProtection.drysuit);
      // A suit in the gear says what the suit was.
      await dive('gearWins', 6, ExposureProtection.shorty, [dry]);
      await dive('unrecorded', 7, null);

      final byId = {
        for (final r in await repository.getFocusFactorRows(
          visibilityScales: const VisibilityScales.uniform(scale),
        ))
          r.diveId: r,
      };
      expect(byId['none']!.suitKey, 'none');
      expect(byId['shorty']!.suitKey, 'wetsuit::shorty');
      expect(byId['wetsuit']!.suitKey, 'wetsuit::');
      expect(byId['semiDry']!.suitKey, 'wetsuit::semi_dry');
      expect(byId['drysuit']!.suitKey, 'drysuit');
      expect(byId['gearWins']!.suitKey, 'drysuit');
      expect(byId['unrecorded']!.suitKey, isNull);
    },
  );

  test('the Insights filter applies', () async {
    await dive('shallow', maxDepth: 8);
    await dive('deep', day: 2, maxDepth: 30);
    final result = await repository.getFocusFactorRows(
      visibilityScales: const VisibilityScales.uniform(scale),
      filter: const DiveFilterState(minDepth: 15),
    );
    expect(result.map((r) => r.diveId), ['deep']);
  });

  test(
    'weight sums the dive weight rows and falls back to the legacy column',
    () async {
      await dive('rows');
      for (final (id, kg) in [('w1', 4.0), ('w2', 3.0)]) {
        await db
            .into(db.diveWeights)
            .insert(
              DiveWeightsCompanion(
                id: Value(id),
                diveId: const Value('rows'),
                weightType: const Value('belt'),
                amountKg: Value(kg),
                createdAt: const Value(0),
              ),
            );
      }
      await dive('legacy', day: 2);
      final byId = {
        for (final r in await repository.getFocusFactorRows(
          visibilityScales: const VisibilityScales.uniform(scale),
        ))
          r.diveId: r,
      };
      expect(byId['rows']!.weight, 7);
      // The helper sets the retired weight_amount column to 6 kg.
      expect(byId['legacy']!.weight, 6);
    },
  );

  test('a zero legacy weight is no recorded weight (issue #3914)', () async {
    await dive('zero', legacyWeight: 0);
    final rows = await repository.getFocusFactorRows(
      visibilityScales: const VisibilityScales.uniform(scale),
    );
    expect(rows.single.weight, isNull);
  });

  test(
    'duration falls back to entry and exit times like the dive page',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final entry = DateTime.utc(2025, 3, 9, 9).millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('timed'),
              diveDateTime: Value(entry),
              entryTime: Value(entry),
              exitTime: Value(entry + 52 * 60 * 1000),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      final byId = {
        for (final r in await repository.getFocusFactorRows(
          visibilityScales: const VisibilityScales.uniform(scale),
        ))
          r.diveId: r,
      };
      expect(byId['timed']!.durationMinutes, 52);
    },
  );

  test('dive types come from every linked type', () async {
    await dive('multi');
    await dive('none', day: 2);
    for (final (id, type) in [('t1', 'reef'), ('t2', 'night')]) {
      await db
          .into(db.diveDiveTypes)
          .insert(
            DiveDiveTypesCompanion(
              id: Value(id),
              diveId: const Value('multi'),
              diveTypeId: Value(type),
              createdAt: const Value(0),
            ),
          );
    }
    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['multi']!.diveTypes, unorderedEquals(['reef', 'night']));
    expect(byId['none']!.diveTypes, isEmpty);
  });

  test('time of day is bucketed by the sun at the site (#3340)', () async {
    // Bonaire: sunrise near 06:49 and sunset near 18:42 on 1 March 2025.
    await db
        .into(db.diveSites)
        .insert(
          const DiveSitesCompanion(
            id: Value('bonaire'),
            name: Value('Bonaire'),
            latitude: Value(12.15),
            longitude: Value(-68.27),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    Future<void> timed(
      String id,
      int hour,
      int minute, {
      int? runtime,
      String? siteId,
    }) => db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(
              DateTime.utc(2025, 3, 1, hour, minute).millisecondsSinceEpoch,
            ),
            entryTime: Value(
              DateTime.utc(2025, 3, 1, hour, minute).millisecondsSinceEpoch,
            ),
            runtime: Value(runtime),
            siteId: Value(siteId),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    // 18:10 plus 50 minutes crosses the site's sunset, and is past 18:00.
    await timed('dusk', 18, 10, runtime: 3000, siteId: 'bonaire');
    await timed('afternoon', 18, 5, runtime: 1200, siteId: 'bonaire');
    await timed('no-site', 18, 10, runtime: 3000);

    final byId = {
      for (final r in await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      ))
        r.diveId: r,
    };
    expect(byId['dusk']!.timeOfDay, TimeOfDayBucket.dusk);
    expect(byId['afternoon']!.timeOfDay, TimeOfDayBucket.afternoon);
    expect(byId['no-site']!.timeOfDay, TimeOfDayBucket.night);
  });

  test(
    'entry method falls back only to a single-method site (#2054)',
    () async {
      for (final (id, stored) in [('both', 'shore,boat'), ('beach', 'shore')]) {
        await db
            .into(db.diveSites)
            .insert(
              DiveSitesCompanion(
                id: Value(id),
                name: Value(id),
                entryMethod: Value(stored),
                createdAt: const Value(0),
                updatedAt: const Value(0),
              ),
            );
      }
      await dive('at-both');
      await dive('at-beach', day: 2);
      await (db.update(db.dives)..where((t) => t.id.equals('at-both'))).write(
        const DivesCompanion(siteId: Value('both')),
      );
      await (db.update(db.dives)..where((t) => t.id.equals('at-beach'))).write(
        const DivesCompanion(siteId: Value('beach')),
      );

      final rows = await repository.getFocusFactorRows(
        visibilityScales: const VisibilityScales.uniform(scale),
      );
      final byId = {for (final r in rows) r.diveId: r};
      expect(byId['at-both']!.entryMethod, isNull);
      expect(byId['at-beach']!.entryMethod, 'shore');
    },
  );

  test('a fresh water dive keys its visibility on the fresh scale '
      '(issue #5212)', () async {
    await dive('lake', visibilityMeters: 10, waterType: 'fresh');
    await dive('sea', day: 2, visibilityMeters: 10, waterType: 'salt');
    final rows = await repository.getFocusFactorRows(
      visibilityScales: const VisibilityScales(
        salt: VisibilityScale.tropical,
        fresh: VisibilityScale.coldWater,
        brackish: VisibilityScale.tropical,
      ),
    );
    final byId = {for (final r in rows) r.diveId: r};
    expect(byId['lake']!.visibilityKey, 'good');
    expect(byId['sea']!.visibilityKey, 'moderate');
  });
}
