import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/built_ins/hidden_built_ins_codec.dart';
import 'package:submersion/core/constants/enums.dart' show EquipmentType;
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/equipment/data/repositories/service_kind_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Service records, as the log service dialog keeps them: a type the dialog
/// offers, a day that has happened, the prices and category it fills in,
/// and the item's last service date the repository moves.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  const t = kSeedTime;

  Future<DateTime?> lastService() async {
    final row = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('suit'))).getSingle();
    return row.lastServiceDate == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.lastServiceDate!);
  }

  /// Stores [day] as the item's last service date directly, as a build
  /// before #4201 did when an older record was logged.
  Future<void> setLastService(DateTime day) =>
      (db.update(db.equipment)..where((e) => e.id.equals('suit'))).write(
        EquipmentCompanion(lastServiceDate: Value(day.millisecondsSinceEpoch)),
      );

  Map<String, Object?> record(String day, {String kind = 'seals'}) => {
    'equipment_id': 'suit',
    'service_kind_id': kind,
    'service_date': day,
  };

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'suit',
            name: 'Drysuit',
            type: 'drysuit',
            createdAt: t,
            updatedAt: t,
            diverId: const Value(kDiverA),
          ),
        );
    await db
        .into(db.serviceKinds)
        .insert(
          ServiceKindsCompanion.insert(
            id: 'seals',
            name: 'Seal check',
            applicableTypes: const Value('["drysuit"]'),
            defaultIntervalDays: const Value(180),
            defaultCost: const Value(40),
            defaultCurrency: const Value('EUR'),
            defaultCategory: const Value('inspection'),
            diverId: const Value(kDiverA),
            createdAt: t,
            updatedAt: t,
          ),
        );
  });
  tearDown(() => tearDownTestDatabase());

  test('a record takes the prices and category the dialog fills in', () async {
    await ServiceScheduleRepository().createSchedule(
      ServiceSchedule(
        id: 'clock',
        equipmentId: 'suit',
        serviceKindId: 'seals',
        defaultCost: 55,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );

    final id = (await h.run([
      createOp('service_records', record('2026-03-01')),
    ])).created.single.id;

    final doc = (await h.one('service_records', id))!;
    expect(doc['category'], 'inspection');
    // The clock's price wins over the type's; the type names the currency.
    expect(doc['cost'], 55);
    expect(doc['currency'], 'EUR');
    expect(await lastService(), DateTime(2026, 3, 1));
  });

  test('a record is edited and deleted, and the date follows', () async {
    final first = (await h.run([
      createOp('service_records', record('2026-01-10')),
    ])).created.single.id;
    final second = (await h.run([
      createOp('service_records', record('2026-02-20')),
    ])).created.single.id;

    final edit = await h.preview([
      updateOp('service_records', second, {'service_date': '2026-01-05'}),
    ]);
    expect(edit.items.single.alsoChanges, {'equipment': 1});
    await h.apply(edit);
    expect(await lastService(), DateTime(2026, 1, 10));

    await h.run([deleteOp('service_records', first)]);
    expect(await lastService(), DateTime(2026, 1, 5));
    final last = await h.preview([deleteOp('service_records', second)]);
    expect(last.items.single.alsoChanges, {'equipment': 1});
    await h.apply(last);
    expect(await lastService(), isNull);
  });

  test('a record keeps its time of day until an edit sets or clears it '
      '(#5851)', () async {
    Future<int?> timeOf(String id) async => (await (db.select(
      db.serviceRecords,
    )..where((r) => r.id.equals(id))).getSingle()).serviceTimeMinutes;

    final id = (await h.run([
      createOp('service_records', {
        ...record('2026-01-10'),
        'service_time_minutes': 750,
      }),
    ])).created.single.id;
    expect(await timeOf(id), 750);

    await h.run([
      updateOp('service_records', id, {'notes': 'Seals greased'}),
    ]);
    expect(await timeOf(id), 750);

    await h.run([
      updateOp('service_records', id, {'service_time_minutes': 480}),
    ]);
    expect(await timeOf(id), 480);

    await h.run([
      updateOp('service_records', id, {'service_time_minutes': null}),
    ]);
    expect(await timeOf(id), isNull);
  });

  // The date is the newest record's (#4201), so a record back-filled from
  // paper leaves it, and the plan says so.
  test('an older record leaves the last service date', () async {
    await h.run([createOp('service_records', record('2026-03-01'))]);

    final plan = await h.preview([
      createOp('service_records', record('2025-03-01')),
    ]);
    expect(plan.items.single.alsoChanges, isEmpty);
    await h.apply(plan);

    expect(await lastService(), DateTime(2026, 3, 1));
  });

  // An item a build before #4201 left on an older date is put right by the
  // next record, even an older one, and the plan says so.
  test('any new record lists the date it puts back to the newest', () async {
    await h.run([createOp('service_records', record('2026-03-01'))]);
    await setLastService(DateTime(2025, 3, 1));

    final plan = await h.preview([
      createOp('service_records', record('2024-03-01')),
    ]);
    expect(plan.items.single.alsoChanges, {'equipment': 1});
    await h.apply(plan);

    expect(await lastService(), DateTime(2026, 3, 1));
  });

  test(
    'a type the dialog would not offer, or a day ahead, is refused',
    () async {
      final hidden = (await ServiceKindRepository().getAllKinds())
          .firstWhere((k) => k.isBuiltIn && k.appliesTo(EquipmentType.drysuit))
          .id;
      await db
          .into(db.diverSettings)
          .insertOnConflictUpdate(
            DiverSettingsCompanion.insert(
              id: 'settings-a',
              diverId: kDiverA,
              createdAt: t,
              updatedAt: t,
              hiddenBuiltInIds: Value(
                encodeHiddenBuiltIns({
                  BuiltInCatalog.serviceKinds.key: {hidden},
                }),
              ),
            ),
          );

      final plan = await h.preview([
        createOp('service_records', record('2026-03-01', kind: hidden)),
        createOp('service_records', record('2999-03-01')),
      ]);

      expect(
        [for (final item in plan.items) item.block?.detail ?? ''],
        [contains('hidden'), contains('1950-01-01')],
      );
    },
  );

  // The log service dialog re-arms the item's reminders after a save.
  test('a record re-arms its item\'s reminders, and a failure there '
      'leaves it saved', () async {
    final asked = <String>[];
    final watched = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        refreshReminders: (itemId) async => asked.add(itemId),
      ),
    );
    await watched.run([createOp('service_records', record('2026-03-01'))]);
    expect(asked, ['suit']);

    final failing = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        refreshReminders: (_) async => throw StateError('no scheduler'),
      ),
    );
    final result = await failing.run([
      createOp('service_records', record('2026-04-01')),
    ]);
    expect(await h.one('service_records', result.created.single.id), isNotNull);
  });

  // The dialog shows the prices it fills in before a save, so the plan does.
  test('a new record lists the category and prices it fills in', () async {
    final plan = await h.preview([
      createOp('service_records', record('2026-03-01')),
    ]);

    final fields = plan.items.single.fields;
    expect(
      {
        for (final key in const ['category', 'cost', 'currency'])
          key: [fields[key]?.newValue, fields[key]?.indirect],
      },
      {
        'category': ['inspection', true],
        'cost': [40, true],
        'currency': ['EUR', true],
      },
    );
  });

  // updateRecord sets the date to the newest record's, so an edit of any
  // field moves it on an item a build before #4201 left on an older date.
  test('any edit lists the date it puts back to the newest', () async {
    final newer = (await h.run([
      createOp('service_records', record('2026-03-01')),
    ])).created.single.id;
    await setLastService(DateTime(2025, 3, 1));

    final plan = await h.preview([
      updateOp('service_records', newer, {'notes': 'New seals'}),
    ]);
    expect(plan.items.single.alsoChanges, {'equipment': 1});
    await h.apply(plan);

    expect(await lastService(), DateTime(2026, 3, 1));
  });

  test('a record keeps a currency', () async {
    final id = (await h.run([
      createOp('service_records', record('2026-03-01')),
    ])).created.single.id;

    final plan = await h.preview([
      updateOp('service_records', id, {'currency': null}),
    ]);

    expect(plan.items.single.block, isNotNull);
  });

  test('deleting every record lists the date it clears', () async {
    final first = (await h.run([
      createOp('service_records', record('2026-01-10')),
    ])).created.single.id;
    final second = (await h.run([
      createOp('service_records', record('2026-02-20')),
    ])).created.single.id;

    final plan = await h.preview([
      deleteOp('service_records', second),
      deleteOp('service_records', first),
    ]);

    expect(plan.items.last.alsoChanges, {'equipment': 1});
  });

  test('several records on one item re-arm its reminders once', () async {
    final asked = <String>[];
    final watched = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        refreshReminders: (itemId) async => asked.add(itemId),
      ),
    );

    await watched.run([
      createOp('service_records', record('2026-01-10')),
      createOp('service_records', record('2026-02-20')),
    ]);

    expect(asked, ['suit']);
  });

  // The dialog lets an existing record go back to no type ("Not set"); a new
  // one needs a type.
  test('an edit can clear a record\'s type, a create cannot', () async {
    final id = (await h.run([
      createOp('service_records', record('2026-03-01')),
    ])).created.single.id;

    await h.run([
      updateOp('service_records', id, {'service_kind_id': null}),
    ]);
    expect((await h.one('service_records', id))!['service_kind_id'], isNull);

    final plan = await h.preview([
      createOp('service_records', {
        ...record('2026-03-02'),
        'service_kind_id': null,
      }),
    ]);
    expect(plan.items.single.block, isNotNull);
  });

  test('a clock and a record of one item re-arm it once', () async {
    final asked = <String>[];
    final watched = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        refreshReminders: (itemId) async => asked.add(itemId),
      ),
    );

    await watched.run([
      createOp('service_schedules', {
        'equipment_id': 'suit',
        'service_kind_id': 'seals',
      }),
      createOp('service_records', record('2026-01-10')),
    ]);

    expect(asked, ['suit']);
  });
  // Issue #5104: a firmware update is not a service. The plan never counts
  // it toward the item's last service date, and it fulfils no service type.
  Future<void> firmwareRecord(String id, DateTime day) => db
      .into(db.serviceRecords)
      .insert(
        ServiceRecordsCompanion.insert(
          id: id,
          equipmentId: 'suit',
          serviceCategory: 'firmwareUpdate',
          serviceDate: day.millisecondsSinceEpoch,
          firmwareVersion: const Value('V95'),
          createdAt: t,
          updatedAt: t,
        ),
      );

  test('a firmware record is no service in the plan', () async {
    await h.run([createOp('service_records', record('2026-03-01'))]);
    await firmwareRecord('fw', DateTime(2026, 10, 1));
    expect(await lastService(), DateTime(2026, 3, 1));

    final create = await h.preview([
      createOp('service_records', record('2025-01-01')),
    ]);
    expect(create.items.single.alsoChanges, isEmpty);

    final older = (await h.run([
      createOp('service_records', record('2026-02-01')),
    ])).created.single.id;
    final delete = await h.preview([deleteOp('service_records', older)]);
    expect(delete.items.single.alsoChanges, isEmpty);
  });

  test('a firmware update names no service type', () async {
    final create = await h.preview([
      createOp('service_records', {
        ...record('2026-03-01'),
        'category': 'firmwareUpdate',
      }),
    ]);
    expect(create.items.single.block, isNotNull);

    final id = (await h.run([
      createOp('service_records', record('2026-03-01')),
    ])).created.single.id;
    final keepsType = await h.preview([
      updateOp('service_records', id, {'category': 'firmwareUpdate'}),
    ]);
    expect(keepsType.items.single.block, isNotNull);

    final dropsType = await h.preview([
      updateOp('service_records', id, {
        'category': 'firmwareUpdate',
        'service_kind_id': null,
        'firmware_version': 'V95',
      }),
    ]);
    expect(dropsType.items.single.block, isNull);
  });

  test('a firmware update needs the version it installed', () async {
    final plan = await h.preview([
      createOp('service_records', {
        ...record('2026-03-01'),
        'service_kind_id': null,
        'category': 'firmwareUpdate',
      }),
    ]);
    expect(plan.items.single.block, isNotNull);
  });

  Future<String?> storedVersion(String id) async => (await (db.select(
    db.serviceRecords,
  )..where((r) => r.id.equals(id))).getSingle()).firmwareVersion;

  test('a firmware record turned into a service drops its version', () async {
    await firmwareRecord('fw', DateTime(2026, 10, 1));
    await h.run([
      updateOp('service_records', 'fw', {'category': 'annual'}),
    ]);
    expect(await storedVersion('fw'), isNull);
  });

  test('an ordinary service keeps no firmware version', () async {
    final id = (await h.run([
      createOp('service_records', {
        ...record('2026-03-01'),
        'firmware_version': 'V95',
      }),
    ])).created.single.id;
    expect(await storedVersion(id), isNull);
  });

  test('an agent logs a firmware update with no service type', () async {
    final plan = await h.preview([
      createOp('service_records', {
        ...record('2026-03-01'),
        'service_kind_id': null,
        'category': 'firmwareUpdate',
        'firmware_version': 'V95',
      }),
    ]);
    expect(plan.items.single.block, isNull);
  });
}
