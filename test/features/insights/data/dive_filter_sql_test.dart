import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/dive_filter_sql.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late ProfileSeriesRepository seriesRepository;

  setUp(() async {
    db = await setUpTestDatabase();
    seriesRepository = ProfileSeriesRepository();
  });
  tearDown(() async {
    await tearDownTestDatabase();
  });

  final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;

  Future<void> insertDive(
    String id, {
    DateTime? date,
    String? siteId,
    String? diveCenterId,
    String? tripId,
    double? maxDepth,
    int? rating,
    int? bottomTimeSeconds,
    bool favorite = false,
    String? computerId,
    String? buddy,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            // dive_date_time holds a wall clock flagged as UTC (the digits
            // on the computer face, stored verbatim), so the fixture has to
            // write the same frame the app does. Passing a LOCAL DateTime's
            // raw epoch would shift the stored wall clock by the machine's
            // UTC offset and quietly move these dives to another day under
            // any non-UTC zone (issue #1368).
            diveDateTime: Value(
              asWallClockUtc(
                date ?? DateTime(2026, 6, 1),
              ).millisecondsSinceEpoch,
            ),
            siteId: Value(siteId),
            diveCenterId: Value(diveCenterId),
            tripId: Value(tripId),
            maxDepth: Value(maxDepth),
            rating: Value(rating),
            bottomTime: Value(bottomTimeSeconds),
            isFavorite: Value(favorite),
            computerId: Value(computerId),
            buddy: Value(buddy),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  /// Registers a dive computer. Issue #1064: these carry no serial number,
  /// mirroring the firmware that never reports one -- attribution must still
  /// work.
  Future<void> insertComputer(String id) async {
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: id,
            name: 'Computer $id',
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  Future<void> insertSite(String id) async {
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: Value(id),
            name: Value('Site $id'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertTag(String id) async {
    await db
        .into(db.tags)
        .insert(
          TagsCompanion(
            id: Value(id),
            name: Value('Tag $id'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> linkTag(String diveId, String tagId) async {
    await db
        .into(db.diveTags)
        .insert(
          DiveTagsCompanion(
            id: Value('$diveId-$tagId'),
            diveId: Value(diveId),
            tagId: Value(tagId),
            createdAt: Value(now),
          ),
        );
  }

  Future<void> insertBuddy(String id, String name) async {
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion(
            id: Value(id),
            name: Value(name),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> linkBuddy(String diveId, String buddyId) async {
    await db
        .into(db.diveBuddies)
        .insert(
          DiveBuddiesCompanion(
            id: Value('$diveId-$buddyId'),
            diveId: Value(diveId),
            buddyId: Value(buddyId),
            createdAt: Value(now),
          ),
        );
  }

  Future<void> insertDiveCenter(String id) async {
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion(
            id: Value(id),
            name: Value('Center $id'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertTrip(String id) async {
    await db
        .into(db.trips)
        .insert(
          TripsCompanion(
            id: Value(id),
            name: Value('Trip $id'),
            startDate: Value(now),
            endDate: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertEquipment(String id) async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion(
            id: Value(id),
            name: Value('Equipment $id'),
            type: const Value('other'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> linkEquipment(String diveId, String equipmentId) async {
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion(
            diveId: Value(diveId),
            equipmentId: Value(equipmentId),
          ),
        );
  }

  // dive_dive_types.dive_type_id carries no FK (see DiveDiveTypes in
  // database.dart), so arbitrary slug strings are valid without seeding a
  // dive_types row.
  Future<void> insertDiveType(String diveId, String diveTypeId) async {
    await db
        .into(db.diveDiveTypes)
        .insert(
          DiveDiveTypesCompanion(
            id: Value('$diveId-$diveTypeId'),
            diveId: Value(diveId),
            diveTypeId: Value(diveTypeId),
            createdAt: Value(now),
          ),
        );
  }

  Future<void> insertTank(
    String diveId,
    String tankId, {
    required double o2Percent,
  }) async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value(tankId),
            diveId: Value(diveId),
            o2Percent: Value(o2Percent),
            hePercent: const Value(0.0),
            tankOrder: const Value(0),
          ),
        );
  }

  Future<void> insertProfilePoint(
    String diveId,
    String id, {
    int timestamp = 0,
    double depth = 30,
    int? decoType,
    double? ceiling,
  }) async {
    await seriesRepository.insertSeries(
      diveId: diveId,
      id: id,
      samples: [
        ProfileSample(
          timestamp: timestamp,
          depth: depth,
          decoType: decoType,
          ceiling: ceiling,
        ),
      ],
      now: now,
    );
  }

  Future<void> insertProfileEvent(
    String diveId,
    String id, {
    String eventType = 'decoStopStart',
  }) async {
    await db
        .into(db.diveProfileEvents)
        .insert(
          DiveProfileEventsCompanion(
            id: Value(id),
            diveId: Value(diveId),
            timestamp: const Value(0),
            eventType: Value(eventType),
            createdAt: Value(now),
          ),
        );
  }

  Future<void> insertCustomField(
    String diveId,
    String key,
    String value,
  ) async {
    await db
        .into(db.diveCustomFields)
        .insert(
          DiveCustomFieldsCompanion(
            id: Value('$diveId-$key'),
            diveId: Value(diveId),
            fieldKey: Value(key),
            fieldValue: Value(value),
            createdAt: Value(now),
          ),
        );
  }

  Future<Set<String>> idsMatching(DiveFilterState filter) async {
    final f = buildFilteredDiveIdSubquery(filter);
    final sql = f.subquery.isEmpty ? 'SELECT id FROM dives' : f.subquery;
    final rows = await db
        .customSelect(sql, variables: f.params.map((p) => Variable(p)).toList())
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  test('empty filter is a no-op (returns all dives)', () async {
    await insertDive('a');
    await insertDive('b');
    final f = buildFilteredDiveIdSubquery(const DiveFilterState());
    expect(f.subquery, '');
    expect(f.params, isEmpty);
    expect(await idsMatching(const DiveFilterState()), {'a', 'b'});
  });

  test('an active axis yields a self-contained fq-aliased subquery', () {
    final s = buildFilteredDiveIdSubquery(const DiveFilterState(siteId: 's1'));
    expect(s.subquery, startsWith('SELECT fq.id FROM dives fq WHERE'));
    expect(s.params, ['s1']);
  });

  test('date range filters inclusively through the end day', () async {
    await insertDive('before', date: DateTime(2026, 1, 1));
    await insertDive('inside', date: DateTime(2026, 6, 15));
    await insertDive('endday', date: DateTime(2026, 6, 30, 23, 0));
    await insertDive('after', date: DateTime(2026, 8, 1));
    final filter = DiveFilterState(
      startDate: DateTime(2026, 6, 1),
      endDate: DateTime(2026, 6, 30),
    );
    expect(await idsMatching(filter), {'inside', 'endday'});
  });

  test('tag filter matches ANY selected tag', () async {
    await insertDive('a');
    await insertDive('b');
    await insertDive('c');
    await insertTag('dry');
    await insertTag('night');
    await linkTag('a', 'dry');
    await linkTag('b', 'night');
    expect(await idsMatching(const DiveFilterState(tagIds: ['dry'])), {'a'});
    expect(await idsMatching(const DiveFilterState(tagIds: ['dry', 'night'])), {
      'a',
      'b',
    });
  });

  test('weekday filter matches ANY selected weekday', () async {
    // 28 days apart (4 whole weeks) guarantees the same weekday regardless
    // of which actual day of the week these calendar dates land on.
    final mondayA = DateTime(2026, 6, 8);
    final mondayB = DateTime(2026, 7, 6);
    final tuesday = DateTime(2026, 6, 9);
    await insertDive('mon-a', date: mondayA);
    await insertDive('mon-b', date: mondayB);
    await insertDive('tue', date: tuesday);

    expect(await idsMatching(DiveFilterState(weekdays: [mondayA.weekday])), {
      'mon-a',
      'mon-b',
    });
    expect(
      await idsMatching(
        DiveFilterState(weekdays: [mondayA.weekday, tuesday.weekday]),
      ),
      {'mon-a', 'mon-b', 'tue'},
    );
  });

  test('weekday filter ANDs with date range when both are set', () async {
    final mondayInRange = DateTime(2026, 6, 8);
    final mondayOutOfRange = DateTime(2026, 7, 6);
    final tuesdayInRange = DateTime(2026, 6, 9);
    await insertDive('mon-in', date: mondayInRange);
    await insertDive('mon-out', date: mondayOutOfRange);
    await insertDive('tue-in', date: tuesdayInRange);

    final filter = DiveFilterState(
      startDate: DateTime(2026, 6, 1),
      endDate: DateTime(2026, 6, 30),
      weekdays: [mondayInRange.weekday],
    );
    expect(await idsMatching(filter), {'mon-in'});
  });

  test('site, depth, rating, favorites axes', () async {
    await insertSite('s1');
    await insertDive(
      'a',
      siteId: 's1',
      maxDepth: 30,
      rating: 5,
      favorite: true,
    );
    await insertDive('b', maxDepth: 10, rating: 2);
    expect(await idsMatching(const DiveFilterState(siteId: 's1')), {'a'});
    expect(await idsMatching(const DiveFilterState(minDepth: 20)), {'a'});
    expect(await idsMatching(const DiveFilterState(minRating: 4)), {'a'});
    expect(await idsMatching(const DiveFilterState(favoritesOnly: true)), {
      'a',
    });
  });

  test(
    'decoOnly axis: recorded signal (stop, no-stop, ceiling-only, event-only, '
    'unrecorded)',
    () async {
      await insertDive('stop'); // deco: a deco_type = 2 point
      await insertDive('noStop'); // no-deco: has deco_type, none is 2
      await insertDive('ceilingOnly'); // deco: positive ceiling, no deco_type
      await insertDive('eventOnly'); // deco: decoStopStart event only
      await insertDive('none'); // unrecorded: no profile data at all

      await insertProfilePoint('stop', 'p-stop-1', decoType: 0);
      await insertProfilePoint('stop', 'p-stop-2', decoType: 2);

      await insertProfilePoint('noStop', 'p-noStop-1', decoType: 0);

      await insertProfilePoint('ceilingOnly', 'p-ceiling-1', ceiling: 3.0);

      await insertProfilePoint('eventOnly', 'p-event-1');
      await insertProfileEvent('eventOnly', 'e-event-1');

      expect(await idsMatching(const DiveFilterState(decoOnly: true)), {
        'stop',
        'ceilingOnly',
        'eventOnly',
      });
      expect(await idsMatching(const DiveFilterState(decoOnly: false)), {
        'noStop',
      });
    },
  );

  test('decoOnly axis: a dive recording no deco signal reads the computed '
      'verdict, as the Insights card does (#4461)', () async {
    Future<void> computed(String diveId, {required bool hadDeco}) => db
        .into(db.diveDecoStatus)
        .insert(
          DiveDecoStatusCompanion.insert(
            diveId: diveId,
            hadDeco: hadDeco,
            computedAt: now,
          ),
        );

    // Profiles with no deco columns at all: only the analysis can say.
    await insertDive('computedDeco');
    await insertProfilePoint('computedDeco', 'p-cd-1');
    await computed('computedDeco', hadDeco: true);
    await insertDive('computedNoDeco');
    await insertProfilePoint('computedNoDeco', 'p-cn-1');
    await computed('computedNoDeco', hadDeco: false);
    // Not analyzed yet (or nothing to analyze): matches neither.
    await insertDive('unanalyzed');
    await insertProfilePoint('unanalyzed', 'p-un-1');

    // A recorded signal outranks a computed verdict left over from before
    // the computer's data arrived.
    await insertDive('stop');
    await insertProfilePoint('stop', 'p-stop-1', decoType: 2);
    await computed('stop', hadDeco: false);
    await insertDive('noStop');
    await insertProfilePoint('noStop', 'p-noStop-1', decoType: 0);
    await computed('noStop', hadDeco: true);

    expect(await idsMatching(const DiveFilterState(decoOnly: true)), {
      'computedDeco',
      'stop',
    });
    expect(await idsMatching(const DiveFilterState(decoOnly: false)), {
      'computedNoDeco',
      'noStop',
    });
  });

  test(
    'noBuddyOnly excludes both legacy and junction-linked buddies',
    () async {
      await insertDive('legacy', buddy: 'Alice');
      await insertDive('none');
      await insertDive('empty', buddy: '');
      await insertBuddy('b1', 'Bob Buddy');
      await insertDive('linked');
      await linkBuddy('linked', 'b1');

      expect(await idsMatching(const DiveFilterState(noBuddyOnly: true)), {
        'none',
        'empty',
      });
    },
  );

  test(
    'bottom-time filter truncates to whole minutes like Duration.inMinutes',
    () async {
      // 149s = 2 min (truncated); with maxBottomTimeMinutes: 2 it must pass.
      await insertDive('short', bottomTimeSeconds: 149);
      await insertDive('long', bottomTimeSeconds: 600);
      expect(
        await idsMatching(const DiveFilterState(maxBottomTimeMinutes: 2)),
        {'short'},
      );
      expect(
        await idsMatching(const DiveFilterState(minBottomTimeMinutes: 5)),
        {'long'},
      );
    },
  );

  test(
    'parity: apply() and the subquery agree on date + bottom-time edges',
    () async {
      // Build domain dives and matching DB rows, then assert both filter paths
      // return the same ids for the same filter.
      final cases = <(String, DateTime, int)>[
        ('a', DateTime(2026, 6, 30, 23, 0), 149),
        ('b', DateTime(2026, 7, 2), 600),
        ('c', DateTime(2026, 5, 1), 61),
      ];
      for (final (id, date, bt) in cases) {
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: Value(id),
                diveDateTime: Value(
                  asWallClockUtc(date).millisecondsSinceEpoch,
                ),
                bottomTime: Value(bt),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }

      for (final filter in <DiveFilterState>[
        DiveFilterState(
          startDate: DateTime(2026, 6, 1),
          endDate: DateTime(2026, 6, 30),
        ),
        const DiveFilterState(maxBottomTimeMinutes: 2),
        const DiveFilterState(minBottomTimeMinutes: 2),
      ]) {
        final applied = await DiveRepository().getDiveIdsMatching(filter);
        final sqld = await idsMatching(filter);
        expect(sqld, applied, reason: 'mismatch for $filter');
      }
    },
  );

  test('broad parity: the id set and buildFilteredDiveIdSubquery agree across '
      'every implemented DiveFilterState axis (spec 9.3 invariant)', () async {
    // This is the general form of the two parity tests above: instead of
    // hand-rolling matching domain Dive + DB row pairs per axis, seed one
    // rich dataset into the real DB, hydrate the domain side the same way
    // production code does (DiveRepository().getAllDives()), and assert
    // getDiveIdsMatching() and buildFilteredDiveIdSubquery() select the
    // same ids for a battery of filters -- one per axis, plus a few
    // multi-axis combinations. That "SQL mirrors apply()" property is what
    // lets getStatistics/getSacVolumePerDive/etc. push filtering into SQL
    // instead of loading every dive into Dart.
    //
    // decoOnly is the one axis deliberately left out of the battery: it is
    // SQL-only. getAllDives does not hydrate profiles and deco-stop events
    // never reach the entity, so apply() cannot classify a dive and does not
    // try. Its own coverage is the decoOnly test above plus
    // deco_filter_providers_test.dart, which pins the entity-backed surfaces
    // to the SQL answer via decoFilteredDiveIdsProvider.

    // --- Parents (FK=ON: must precede the dives that reference them) ---
    await insertSite('s1');
    await insertSite('s2');
    await insertSite('s3');
    await insertDiveCenter('c1');
    await insertDiveCenter('c2');
    await insertTrip('t1');
    await insertTag('dry');
    await insertTag('night');
    await insertEquipment('eq1');
    await insertEquipment('eq2');
    await insertComputer('dc-a');
    await insertComputer('dc-b');
    await insertComputer('dc-c');

    // --- Dives: deliberately varied so every axis below both includes and
    // excludes at least one dive (a filter that trivially matches
    // everything, or nothing, couldn't catch a real apply()/SQL mismatch).
    await insertDive(
      'd1',
      date: DateTime(2026, 1, 10),
      siteId: 's1',
      diveCenterId: 'c1',
      tripId: 't1',
      maxDepth: 18.0,
      rating: 3,
      bottomTimeSeconds: 2400, // 40 min
      buddy: 'Alice Diver',
    );
    await insertDive(
      'd2',
      date: DateTime(2026, 2, 5),
      siteId: 's2',
      diveCenterId: 'c1',
      maxDepth: 30.0,
      rating: 5,
      bottomTimeSeconds: 3300, // 55 min
      favorite: true,
      computerId: 'dc-b',
      buddy: 'Bob Buddy',
    );
    // d3: nulls across depth/rating/computerId, and no tanks/tags/
    // equipment/custom fields at all -- exercises every null-exclusion and
    // empty-membership branch on both sides.
    await insertDive(
      'd3',
      date: DateTime(2026, 3, 20),
      tripId: 't1',
      bottomTimeSeconds: 900, // 15 min
    );
    await insertDive(
      'd4',
      date: DateTime(2026, 4, 1),
      siteId: 's1',
      diveCenterId: 'c2',
      maxDepth: 45.0,
      rating: 2,
      bottomTimeSeconds: 1200, // 20 min
      computerId: 'dc-a',
    );
    // d5: two tanks (100% and 21%) so the O2 axis actually exercises
    // ANY-tank-matches semantics rather than a single-tank dive.
    await insertDive(
      'd5',
      date: DateTime(2026, 5, 15),
      siteId: 's3',
      diveCenterId: 'c2',
      maxDepth: 12.0,
      rating: 4,
      bottomTimeSeconds: 3600, // 60 min
      favorite: true,
      computerId: 'dc-c',
    );
    await insertDive(
      'd6',
      date: DateTime(2026, 6, 25, 23, 0),
      siteId: 's2',
      maxDepth: 25.0,
      bottomTimeSeconds: 480, // 8 min
      computerId: 'dc-b',
    );
    await insertDive(
      'd7',
      date: DateTime(2025, 12, 31),
      siteId: 's1',
      diveCenterId: 'c1',
      maxDepth: 5.0,
      rating: 1,
      bottomTimeSeconds: 6000, // 100 min
    );

    // dive_dive_types: no FK, so slugs need no parent row.
    await insertDiveType('d1', 'wreck');
    await insertDiveType('d2', 'cave');
    await insertDiveType('d3', 'training');
    await insertDiveType('d4', 'deep');
    await insertDiveType('d5', 'reef');
    await insertDiveType('d6', 'wreck');
    await insertDiveType('d7', 'training');

    // tags: multi-membership so single- and multi-tag (ANY) both discriminate.
    await linkTag('d1', 'dry');
    await linkTag('d2', 'dry');
    await linkTag('d2', 'night');
    await linkTag('d4', 'night');
    await linkTag('d5', 'dry');
    await linkTag('d7', 'night');

    // buddies: d6 has NO legacy dives.buddy text, only a junction-table
    // buddy whose name matches the 'alice' filter. The modern dive editor
    // writes only the junction, so the buddy filter must match through it
    // (#757); d1 covers the legacy scalar column.
    await insertBuddy('b1', 'Alice Junction');
    await linkBuddy('d6', 'b1');

    // equipment: ANY-match axis.
    await linkEquipment('d1', 'eq1');
    await linkEquipment('d2', 'eq1');
    await linkEquipment('d2', 'eq2');
    await linkEquipment('d4', 'eq2');
    await linkEquipment('d6', 'eq1');

    // tanks: ANY-tank O2 axis. d3 has none (must be excluded once an O2
    // bound is set); d5 has two, only one of which clears a high bound.
    await insertTank('d1', 'tank-d1', o2Percent: 21.0);
    await insertTank('d2', 'tank-d2', o2Percent: 32.0);
    await insertTank('d4', 'tank-d4', o2Percent: 18.0);
    await insertTank('d5', 'tank-d5-a', o2Percent: 100.0);
    await insertTank('d5', 'tank-d5-b', o2Percent: 21.0);
    await insertTank('d6', 'tank-d6', o2Percent: 21.0);
    await insertTank('d7', 'tank-d7', o2Percent: 21.0);

    // equipment through a tank link: a cylinder the registry matched to
    // d5's first tank, with no dive_equipment row at all.
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'cyl1',
            name: 'Cylinder',
            type: 'tank',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-d5-a')))
        .write(const DiveTanksCompanion(equipmentId: Value('cyl1')));

    // custom fields: shared key with varied values so key-only and
    // key+value-substring both discriminate.
    await insertCustomField('d1', 'visMeters', '20');
    await insertCustomField('d2', 'visMeters', '5');
    await insertCustomField('d4', 'buddyCert', 'AOW');
    await insertCustomField('d6', 'visMeters', '15');

    // The other id path: what the table, map and export views narrow by.
    final repo = DiveRepository();
    expect(
      (await repo.getAllDives()).length,
      7,
      reason: 'all seeded dives hydrated',
    );

    final battery = <String, DiveFilterState>{
      'date range': DiveFilterState(
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 6, 1),
      ),
      'siteId': const DiveFilterState(siteId: 's1'),
      'diveTypeId': const DiveFilterState(diveTypeId: 'wreck'),
      'diveCenterId': const DiveFilterState(diveCenterId: 'c1'),
      'tripId': const DiveFilterState(tripId: 't1'),
      'single tag': const DiveFilterState(tagIds: ['dry']),
      'weekday (ANY)': DiveFilterState(
        weekdays: [DateTime(2026, 1, 10).weekday, DateTime(2026, 4, 1).weekday],
      ),
      'multi tag (ANY)': const DiveFilterState(tagIds: ['dry', 'night']),
      'equipment (ANY)': const DiveFilterState(equipmentIds: ['eq1']),
      'equipment via a tank link': const DiveFilterState(
        equipmentIds: ['cyl1'],
      ),
      'minDepth (null-exclusion)': const DiveFilterState(minDepth: 20),
      'maxDepth (null-exclusion)': const DiveFilterState(maxDepth: 20),
      'favoritesOnly': const DiveFilterState(favoritesOnly: true),
      'buddyNameFilter': const DiveFilterState(buddyNameFilter: 'alice'),
      'noBuddyOnly': const DiveFilterState(noBuddyOnly: true),
      'noRoleOnly': const DiveFilterState(noRoleOnly: true),
      'noWaterType': const DiveFilterState(noWaterType: true),
      'noEntryMethodOnly': const DiveFilterState(noEntryMethodOnly: true),
      'buddyId': const DiveFilterState(buddyId: 'b1'),
      // The buddy page's "View all" shape: a saved id list plus the live
      // link. d1 is in the list but only names Alice in legacy text.
      'buddyId + saved diveIds': const DiveFilterState(
        diveIds: ['d1', 'd6'],
        buddyId: 'b1',
      ),
      'diveIds': const DiveFilterState(diveIds: ['d1', 'd4']),
      'gasClass nitrox': const DiveFilterState(gasClass: DiveGasClass.nitrox),
      'gasClass air': const DiveFilterState(gasClass: DiveGasClass.air),
      'minRating (null-exclusion)': const DiveFilterState(minRating: 4),
      'minBottomTimeMinutes': const DiveFilterState(minBottomTimeMinutes: 30),
      'maxBottomTimeMinutes': const DiveFilterState(maxBottomTimeMinutes: 20),
      'computerId': const DiveFilterState(computerId: 'dc-a'),
      'customFieldKey only': const DiveFilterState(customFieldKey: 'visMeters'),
      'customFieldKey + value substring': const DiveFilterState(
        customFieldKey: 'visMeters',
        customFieldValue: '1',
      ),
      'combo: tag + gas class': const DiveFilterState(
        tagIds: ['dry'],
        gasClass: DiveGasClass.nitrox,
      ),
      'combo: center + rating': const DiveFilterState(
        diveCenterId: 'c1',
        minRating: 3,
      ),
      'combo: equipment + favorites': const DiveFilterState(
        equipmentIds: ['eq1', 'eq2'],
        favoritesOnly: true,
      ),
    };

    for (final entry in battery.entries) {
      final filter = entry.value;
      final applied = await DiveRepository().getDiveIdsMatching(filter);
      final sqld = await idsMatching(filter);
      expect(
        sqld,
        applied,
        reason:
            '${entry.key}: buildFilteredDiveIdSubquery and '
            'getDiveIdsMatching must select the same dive ids '
            '(filter: $filter)',
      );
    }

    // Hand-verified expected sets for the axes prioritized by the review
    // (O2 any-tank, equipment any-match, multi-tag, custom field
    // key/value, computerId, diveCenterId, depth/rating
    // null-exclusion), so a bug shared by BOTH apply() and the SQL builder
    // can't hide behind their mutual agreement.
    expect(await idsMatching(battery['siteId']!), {'d1', 'd4', 'd7'});
    // A cylinder used on a dive through its tank counts as used there, as
    // the equipment statistics count it.
    expect(await idsMatching(battery['equipment via a tank link']!), {'d5'});
    expect(await idsMatching(battery['diveCenterId']!), {'d1', 'd2', 'd7'});
    expect(await idsMatching(battery['equipment (ANY)']!), {'d1', 'd2', 'd6'});
    expect(await idsMatching(battery['multi tag (ANY)']!), {
      'd1',
      'd2',
      'd4',
      'd5',
      'd7',
    });
    expect(await idsMatching(battery['minDepth (null-exclusion)']!), {
      'd2',
      'd4',
      'd6',
    }, reason: 'd3 (null maxDepth) must be excluded once minDepth is set');
    expect(await idsMatching(battery['minRating (null-exclusion)']!), {
      'd2',
      'd5',
    }, reason: 'd3/d6 (null rating) must be excluded once minRating is set');
    expect(await idsMatching(battery['gasClass nitrox']!), {
      'd2',
      'd5',
    }, reason: "d5's two back gas cylinders include a 100% one (#5510)");
    expect(await idsMatching(battery['computerId']!), {'d4'});
    expect(
      await idsMatching(battery['buddyNameFilter']!),
      {'d1', 'd6'},
      reason:
          'buddy filter must match junction-table buddies (d6, no legacy '
          'scalar) as well as the legacy dives.buddy column (d1) -- #757',
    );
    expect(await repo.getDiveIdsMatching(battery['buddyNameFilter']!), {
      'd1',
      'd6',
    }, reason: 'the id set must consult dive_buddies, not only dives.buddy');
    expect(
      await idsMatching(battery['noBuddyOnly']!),
      {'d3', 'd4', 'd5', 'd7'},
      reason:
          'no-buddy filter must exclude both the legacy scalar column (d1, '
          'd2) and junction-linked buddies (d6)',
    );
    expect(
      (await DiveRepository().getDiveSummaries(
        filter: battery['buddyNameFilter']!,
      )).map((s) => s.id).toSet(),
      {'d1', 'd6'},
      reason:
          'repository SQL filter (getDiveSummaries) must match junction '
          'buddies too',
    );
    // buddyId is a live junction-link check (#1919): the dive list's SQL,
    // this subquery and apply() must all keep only d6, never d1's legacy
    // "Alice" text, and must drop a saved id that has no link.
    for (final key in ['buddyId', 'buddyId + saved diveIds']) {
      final filter = battery[key]!;
      expect(await idsMatching(filter), {'d6'}, reason: '$key: subquery');
      expect(await repo.getDiveIdsMatching(filter), {
        'd6',
      }, reason: '$key: id set');
      expect(
        (await DiveRepository().getDiveSummaries(
          filter: filter,
        )).map((s) => s.id).toSet(),
        {'d6'},
        reason: '$key: repository SQL filter (getDiveSummaries)',
      );
    }
    expect(await idsMatching(battery['customFieldKey + value substring']!), {
      'd6',
    }, reason: "only d6's visMeters value ('15') contains '1'");
    expect(await idsMatching(battery['combo: tag + gas class']!), {'d2', 'd5'});
    expect(await idsMatching(battery['combo: center + rating']!), {'d1', 'd2'});
    expect(await idsMatching(battery['combo: equipment + favorites']!), {'d2'});
  });
}
