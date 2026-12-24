import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_kind_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_record_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart'
    as domain;
import 'package:submersion/features/notifications/data/repositories/scheduled_notification_repository.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  Future<void> linkDive(
    String id,
    String equipmentId, {
    int daysAgo = 1,
  }) async {
    // Dive times are stored as wall clock flagged UTC. A true instant lands on
    // the next day in the evening west of UTC, making yesterday's dive today's.
    final ms = asWallClockUtc(
      DateTime.now(),
    ).subtract(Duration(days: daysAgo)).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: ms,
            createdAt: ms,
            updatedAt: ms,
          ).copyWith(runtime: const Value(3600)),
        );
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: id, equipmentId: equipmentId),
        );
  }

  test('an overdue dives clock schedules one reminder per anchor', () async {
    final reg = await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: '',
        name: 'Reg',
        type: EquipmentType.regulator,
        purchaseDate: DateTime(2025, 1, 1),
      ),
    );
    final scheduleRepo = ServiceScheduleRepository();
    final regService = (await scheduleRepo.getSchedulesForEquipment(
      reg.id,
    )).firstWhere((s) => s.serviceKindId == 'regulator-service');
    // Days trigger far away, dives trigger overdue.
    await scheduleRepo.updateSchedule(
      regService.copyWith(intervalDays: 3650, intervalDives: 1),
    );
    await linkDive('d1', reg.id);
    await linkDive('d2', reg.id);

    await NotificationScheduler().scheduleAll(settings: const AppSettings());
    var rows = await db.select(db.scheduledNotifications).get();
    final usage = rows.where(
      (r) => r.reminderDaysBefore == kUsageReminderDaysBefore,
    );
    expect(usage, hasLength(1));
    expect(usage.single.scheduleId, regService.id);
    // The row is tied to the usage period it was armed against (from the
    // purchase day, with no record yet, in the dive wall-clock frame), not
    // to the wall clock.
    expect(
      usage.single.createdAt,
      DateTime.utc(2025, 1, 1).millisecondsSinceEpoch,
    );

    // Idempotent across runs and across the expiry sweep.
    await NotificationScheduler().scheduleAll(settings: const AppSettings());
    await ScheduledNotificationRepository().deleteExpired();
    rows = await db.select(db.scheduledNotifications).get();
    expect(
      rows.where((r) => r.reminderDaysBefore == kUsageReminderDaysBefore),
      hasLength(1),
    );
  });

  test(
    'a service record logged before the reminder fires cancels it',
    () async {
      final reg = await EquipmentRepository().createEquipment(
        EquipmentItem(
          id: '',
          name: 'Reg',
          type: EquipmentType.regulator,
          purchaseDate: DateTime(2025, 1, 1),
        ),
      );
      final scheduleRepo = ServiceScheduleRepository();
      final regService = (await scheduleRepo.getSchedulesForEquipment(
        reg.id,
      )).firstWhere((s) => s.serviceKindId == 'regulator-service');
      // Two dives against a two-dive interval: overdue now, and after the
      // record the full interval remains, well outside the due-soon band.
      await scheduleRepo.updateSchedule(
        regService.copyWith(intervalDays: 3650, intervalDives: 2),
      );
      await linkDive('d1', reg.id);
      await linkDive('d2', reg.id);
      await NotificationScheduler().scheduleAll(settings: const AppSettings());
      expect(
        (await db.select(db.scheduledNotifications).get()).where(
          (r) => r.reminderDaysBefore == kUsageReminderDaysBefore,
        ),
        hasLength(1),
      );

      // Servicing the regulator today moves the anchor past the dive.
      final now = DateTime.now();
      await ServiceRecordRepository().createRecord(
        domain.ServiceRecord(
          id: '',
          equipmentId: reg.id,
          serviceCategory: ServiceCategory.annual,
          serviceKindId: 'regulator-service',
          serviceDate: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await NotificationScheduler().scheduleAll(settings: const AppSettings());
      expect(
        (await db.select(db.scheduledNotifications).get()).where(
          (r) => r.reminderDaysBefore == kUsageReminderDaysBefore,
        ),
        isEmpty,
      );
    },
  );

  test(
    'a record that leaves the clock still due replaces the old reminder',
    () async {
      final reg = await EquipmentRepository().createEquipment(
        EquipmentItem(
          id: '',
          name: 'Reg',
          type: EquipmentType.regulator,
          purchaseDate: DateTime(2025, 1, 1),
        ),
      );
      final scheduleRepo = ServiceScheduleRepository();
      final regService = (await scheduleRepo.getSchedulesForEquipment(
        reg.id,
      )).firstWhere((s) => s.serviceKindId == 'regulator-service');
      await scheduleRepo.updateSchedule(
        regService.copyWith(intervalDays: 3650, intervalDives: 1),
      );
      await linkDive('d1', reg.id, daysAgo: 3);
      await NotificationScheduler().scheduleAll(settings: const AppSettings());
      final first = (await db.select(db.scheduledNotifications).get())
          .where((r) => r.reminderDaysBefore == kUsageReminderDaysBefore)
          .single;
      // The row carries the purchase-day usage period it was armed against.
      expect(first.createdAt, DateTime.utc(2025, 1, 1).millisecondsSinceEpoch);

      // Today's record moves the anchor, and a dive after the record keeps
      // the one-dive clock overdue: the old reminder must go and exactly one
      // new one, tied to the new anchor, must stand.
      await linkDive('d2', reg.id, daysAgo: -1);
      final now = DateTime.now();
      await ServiceRecordRepository().createRecord(
        domain.ServiceRecord(
          id: '',
          equipmentId: reg.id,
          serviceCategory: ServiceCategory.annual,
          serviceKindId: 'regulator-service',
          serviceDate: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await NotificationScheduler().scheduleAll(settings: const AppSettings());
      final rows = (await db.select(db.scheduledNotifications).get())
          .where((r) => r.reminderDaysBefore == kUsageReminderDaysBefore)
          .toList();
      expect(rows, hasLength(1));
      expect(rows.single.id, isNot(first.id));
      // A record with no time of day counts from the start of its day, in
      // the dive wall-clock frame (issue #5851).
      expect(
        rows.single.createdAt,
        DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch,
      );
    },
  );

  test('a later service the same day arms its own reminder (#5851)', () async {
    final reg = await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: '',
        name: 'Reg',
        type: EquipmentType.regulator,
        purchaseDate: DateTime(2025, 1, 1),
      ),
    );
    final scheduleRepo = ServiceScheduleRepository();
    final regService = (await scheduleRepo.getSchedulesForEquipment(
      reg.id,
    )).firstWhere((s) => s.serviceKindId == 'regulator-service');
    await scheduleRepo.updateSchedule(
      regService.copyWith(intervalDays: 3650, intervalDives: 1),
    );
    final ago = DateTime.now().subtract(const Duration(days: 3));
    final day = DateTime(ago.year, ago.month, ago.day);
    // Dives are wall clock flagged UTC: one at 08:00, one at 16:00.
    for (final (id, hour) in [('d1', 8), ('d2', 16)]) {
      final ms = DateTime.utc(
        day.year,
        day.month,
        day.day,
        hour,
      ).millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ).copyWith(runtime: const Value(3600)),
          );
      await db
          .into(db.diveEquipment)
          .insert(
            DiveEquipmentCompanion.insert(diveId: id, equipmentId: reg.id),
          );
    }
    Future<void> serviceAt(int minutes) async {
      final now = DateTime.now();
      await ServiceRecordRepository().createRecord(
        domain.ServiceRecord(
          id: '',
          equipmentId: reg.id,
          serviceCategory: ServiceCategory.annual,
          serviceKindId: 'regulator-service',
          serviceDate: day,
          serviceTimeMinutes: minutes,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await NotificationScheduler().scheduleAll(settings: const AppSettings());
    }

    Future<List<ScheduledNotification>> usageRows() async =>
        (await db.select(db.scheduledNotifications).get())
            .where((r) => r.reminderDaysBefore == kUsageReminderDaysBefore)
            .toList();

    // 06:00 service: both dives count, the one-dive clock is overdue.
    await serviceAt(6 * 60);
    final first = (await usageRows()).single;

    // 13:00 service the same day: the 16:00 dive keeps it overdue, and
    // this new period gets its own reminder in place of the first one's.
    await serviceAt(13 * 60);
    final rows = await usageRows();
    expect(rows, hasLength(1));
    expect(rows.single.id, isNot(first.id));
    expect(
      rows.single.createdAt,
      DateTime.utc(day.year, day.month, day.day, 13).millisecondsSinceEpoch,
    );
  });

  test('a cycles clock on unpowered gear schedules its reminder', () async {
    // A BCD counts no battery cycles by default; a cycles clock (inherited
    // here from its kind) opts it in, or this reminder could never fire.
    // Two cycles, not one: a count's due-soon band rounds up to a whole
    // cycle, so a one-cycle clock is due at zero and would pass regardless.
    final bcd = await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: '',
        name: 'BCD',
        type: EquipmentType.bcd,
        purchaseDate: DateTime(2025, 1, 1),
      ),
    );
    final t = DateTime(2025);
    final kind = await ServiceKindRepository().createKind(
      ServiceKind(
        id: 'charge',
        name: 'Charge',
        exposureIntervals: const {ExposureUnit.cycles: 2},
        createdAt: t,
        updatedAt: t,
      ),
    );
    final schedule = await ServiceScheduleRepository().createSchedule(
      ServiceSchedule(
        id: '',
        equipmentId: bcd.id,
        serviceKindId: kind.id,
        createdAt: t,
        updatedAt: t,
      ),
    );
    await linkDive('d1', bcd.id);
    await linkDive('d2', bcd.id);

    await NotificationScheduler().scheduleAll(settings: const AppSettings());
    final rows = await db.select(db.scheduledNotifications).get();
    expect(
      rows.where(
        (r) =>
            r.reminderDaysBefore == kUsageReminderDaysBefore &&
            r.scheduleId == schedule.id,
      ),
      hasLength(1),
    );
  });

  test('an ok usage clock schedules nothing', () async {
    final reg = await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: '',
        name: 'Reg',
        type: EquipmentType.regulator,
        purchaseDate: DateTime(2025, 1, 1),
      ),
    );
    await linkDive('d1', reg.id);
    await NotificationScheduler().scheduleAll(settings: const AppSettings());
    final rows = await db.select(db.scheduledNotifications).get();
    expect(
      rows.where((r) => r.reminderDaysBefore == kUsageReminderDaysBefore),
      isEmpty,
    );
  });
}
