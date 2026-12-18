import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_service_status_repository.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_service_status_providers.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The service engine's verdicts reach SQL through the local cache (#2365
/// PR 3), and the `serviceDue` field agrees with the row badges.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final now = DateTime.now();
  int daysAgo(int d) => now.subtract(Duration(days: d)).millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    final ms = now.millisecondsSinceEpoch;
    for (final id in ['me', 'other']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: ms,
              updatedAt: ms,
            ),
          );
    }
    // One regulator per verdict, each with a single date clock.
    Future<void> item(
      String id, {
      required int days,
      required int anchor,
    }) async {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'regulator',
              diverId: const Value('me'),
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      await db
          .into(db.serviceSchedules)
          .insert(
            ServiceSchedulesCompanion.insert(
              id: 'sch-$id',
              equipmentId: id,
              serviceKindId: 'regulator-service',
              intervalDays: Value(days),
              anchorDate: Value(daysAgo(anchor)),
              createdAt: ms,
              updatedAt: ms,
            ),
          );
    }

    await item('late', days: 30, anchor: 400);
    await item('soon', days: 30, anchor: 25);
    await item('fresh', days: 365, anchor: 1);
    await prefs.setString(currentDiverIdKey, 'me');
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    // A live listener, as the list page keeps: the cache follows the clocks.
    final sub = container.listen(
      equipmentServiceStatusCacheProvider,
      (_, _) {},
    );
    addTearDown(sub.close);
  });
  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  final equipment = appQueryRegistry.entityFor(QuerySubject.equipment);
  final parser = QueryParser(
    appQueryRegistry,
    equipment,
    ParseContext(
      prefs: kMetricPrefs,
      now: DateTime(2026, 9, 28),
      names: const MapNameResolver({}),
    ),
  );

  Future<Set<String>> sqlIds(String text) async {
    final node = (parser.parse(text) as ParseOk).node;
    expect(validateQuery(node, equipment, appQueryRegistry), isEmpty);
    final q = compileQuery(node, equipment, appQueryRegistry);
    final rows = await db
        .customSelect(
          q.idSubquery(),
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  test("the cache holds each active item's worst severity", () async {
    await container.read(equipmentServiceStatusCacheProvider.future);
    expect(await EquipmentServiceStatusRepository().severities(), {
      'late': 'overdue',
      'soon': 'dueSoon',
      'fresh': 'ok',
    });
  });

  test("the serviceDue field matches the engine's worst clocks", () async {
    await container.read(equipmentServiceStatusCacheProvider.future);
    // equipmentWorstClockProvider is what the row badges read.
    final worst = await container.read(equipmentWorstClockProvider.future);
    Set<String> having(bool Function(ServiceClockSeverity) keep) => {
      for (final e in worst.entries)
        if (keep(e.value.status.severity)) e.key,
    };
    expect(
      await sqlIds('serviceDue in [dueSoon, overdue]'),
      having((s) => s != ServiceClockSeverity.ok),
    );
    expect(
      await sqlIds('serviceDue = overdue'),
      having((s) => s == ServiceClockSeverity.overdue),
    );
    expect(
      await sqlIds('serviceDue = dueSoon'),
      having((s) => s == ServiceClockSeverity.dueSoon),
    );
  });

  test('a switch mid-evaluation never keeps the old verdicts', () async {
    // The first evaluation (for 'me') is still in flight when the diver
    // changes; whichever finishes last, the cache must end as 'other''s.
    final first = container.read(equipmentServiceStatusCacheProvider.future);
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver('other');
    await first.catchError((_) {});
    await container.read(equipmentServiceStatusCacheProvider.future);
    await pumpEventQueue();
    expect(await EquipmentServiceStatusRepository().severities(), isEmpty);
  });

  Future<Map<String, Object?>> cacheRow(String id) async =>
      (await db
              .customSelect(
                'SELECT severity, due_date, soonest_due_date '
                'FROM equipment_service_status WHERE equipment_id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data;

  test('the cache holds the soonest dated clock, not the worst one', () async {
    final ms = now.millisecondsSinceEpoch;
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'mixed',
            name: 'mixed',
            type: 'regulator',
            diverId: const Value('me'),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    // A dive clock of one dive, already used up: overdue, with no date.
    await db
        .into(db.serviceSchedules)
        .insert(
          ServiceSchedulesCompanion.insert(
            id: 'sch-mixed-dives',
            equipmentId: 'mixed',
            serviceKindId: 'regulator-service',
            intervalDives: const Value(1),
            anchorDate: Value(daysAgo(10)),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    // A date clock due ten days from now.
    final anchor = daysAgo(20);
    await db
        .into(db.serviceSchedules)
        .insert(
          ServiceSchedulesCompanion.insert(
            id: 'sch-mixed-days',
            equipmentId: 'mixed',
            serviceKindId: 'computer-battery',
            intervalDays: const Value(30),
            anchorDate: Value(anchor),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: daysAgo(5),
            createdAt: ms,
            updatedAt: ms,
          ).copyWith(diverId: const Value('me'), runtime: const Value(3600)),
        );
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: 'd1', equipmentId: 'mixed'),
        );

    await container.read(equipmentServiceStatusCacheProvider.future);
    await pumpEventQueue();
    await container.read(equipmentServiceStatusCacheProvider.future);

    final clocks = await container.read(activeEquipmentClocksProvider.future);
    final statuses = clocks.singleWhere((e) => e.item.id == 'mixed').statuses;
    expect(statuses, hasLength(2));
    // The worst clock is the used-up dive clock; the date clock due in ten
    // days falls due before any date the dive clock carries.
    final soonest = statuses
        .map((s) => s.dueDate?.millisecondsSinceEpoch)
        .whereType<int>()
        .reduce((a, b) => a < b ? a : b);
    final row = await cacheRow('mixed');
    expect(row['severity'], 'overdue');
    expect(row['due_date'], isNot(soonest));
    expect(row['soonest_due_date'], soonest);
    // A clock starts on its anchor's calendar day and comes due 30
    // calendar days on, whatever DST does between (issue #5851).
    final anchorAt = DateTime.fromMillisecondsSinceEpoch(anchor);
    expect(
      soonest,
      DateTime(
        anchorAt.year,
        anchorAt.month,
        anchorAt.day + 30,
      ).millisecondsSinceEpoch,
    );
  });

  test('a row from before the upgrade gains its soonest date', () async {
    await container.read(equipmentServiceStatusCacheProvider.future);
    final before = await cacheRow('soon');
    // As an upgraded database holds it: same verdict, no soonest date.
    await EquipmentServiceStatusRepository().replaceAll({
      'soon': (
        severity: before['severity']! as String,
        dueDate: before['due_date'] as int?,
        soonestDueDate: null,
      ),
    }, computedAt: 1);
    expect((await cacheRow('soon'))['soonest_due_date'], isNull);

    container.invalidate(activeEquipmentClocksProvider);
    await container.read(equipmentServiceStatusCacheProvider.future);

    expect((await cacheRow('soon'))['soonest_due_date'], before['due_date']);
  });

  /// A regulator whose one date clock (30 days) falls due at the start of
  /// the day [days] after today: a clock starts on its anchor's calendar day
  /// (issue #5851), so it is due at a midnight, between [days] - 1 and
  /// [days] whole days from now.
  Future<void> dueIn(String id, int days) async {
    final ms = now.millisecondsSinceEpoch;
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'regulator',
            diverId: const Value('me'),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    await db
        .into(db.serviceSchedules)
        .insert(
          ServiceSchedulesCompanion.insert(
            id: 'sch-$id',
            equipmentId: id,
            serviceKindId: 'computer-battery',
            intervalDays: const Value(30),
            anchorDate: Value(
              DateTime(
                now.year,
                now.month,
                now.day + days - 30,
              ).millisecondsSinceEpoch,
            ),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
  }

  test(
    'serviceDueInDays counts whole days to the soonest dated clock',
    () async {
      // Due at today's midnight, 14 and 15 whole days out.
      await dueIn('hours', 0);
      await dueIn('d14', 15);
      await dueIn('d15', 16);
      final ms = now.millisecondsSinceEpoch;
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'none',
              name: 'none',
              type: 'bcd',
              diverId: const Value('me'),
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      container.invalidate(activeEquipmentClocksProvider);
      await container.read(equipmentServiceStatusCacheProvider.future);

      // 'late' is long past due (negative days); 'soon' about five days out.
      expect(await sqlIds('serviceDueInDays <= 14'), {
        'late',
        'soon',
        'hours',
        'd14',
      });
      expect(await sqlIds('serviceDueInDays <= 0'), {'late', 'hours'});
      expect(await sqlIds('serviceDueInDays:none'), {'none'});
    },
  );

  test('serviceDueInDays agrees with daysUntilDue', () async {
    await dueIn('d14', 15);
    container.invalidate(activeEquipmentClocksProvider);
    await container.read(equipmentServiceStatusCacheProvider.future);
    final clocks = await container.read(activeEquipmentClocksProvider.future);
    for (final e in clocks) {
      final days = e.statuses.single.daysUntilDue!;
      final row = await db
          .customSelect(
            'SELECT (soonest_due_date - '
            "CAST(strftime('%s','now') AS INTEGER) * 1000) / 86400000 AS d "
            'FROM equipment_service_status WHERE equipment_id = ?',
            variables: [Variable(e.item.id)],
          )
          .getSingle();
      expect(row.read<int>('d'), days, reason: e.item.id);
      expect(
        await sqlIds('serviceDueInDays = $days'),
        contains(e.item.id),
        reason: e.item.id,
      );
    }
  });

  test('a diver switch rewrites the cache', () async {
    await container.read(equipmentServiceStatusCacheProvider.future);
    // 'other' owns no gear and nothing is shared with them.
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver('other');
    await container.read(equipmentServiceStatusCacheProvider.future);
    expect(await EquipmentServiceStatusRepository().severities(), isEmpty);
  });
}
