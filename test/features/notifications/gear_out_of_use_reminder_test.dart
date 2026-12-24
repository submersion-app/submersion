import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_database.dart';
import 'helpers/recording_notification_service.dart';

/// Gear the diver does not own must never raise a service reminder (issue
/// #3326), not even one armed while it was still marked Active. The same
/// holds for gear retired, sold or only wanted.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late EquipmentRepository equipment;
  late RecordingNotificationService service;

  setUp(() async {
    db = await setUpTestDatabase();
    equipment = EquipmentRepository();
    service = RecordingNotificationService();
  });
  tearDown(tearDownTestDatabase);

  /// A cylinder whose clocks are due in 40 days, so every reminder day is
  /// still ahead.
  Future<EquipmentItem> cylinder(String name) async {
    final item = await equipment.createEquipment(
      EquipmentItem(id: '', name: name, type: EquipmentType.tank),
    );
    final schedules = ServiceScheduleRepository();
    for (final s in await schedules.getSchedulesForEquipment(item.id)) {
      await schedules.updateSchedule(
        s.copyWith(
          anchorDate: DateTime.now().add(
            Duration(days: 40 - (s.intervalDays ?? 365)),
          ),
        ),
      );
    }
    return item;
  }

  Future<void> scheduleAll() => NotificationScheduler(
    notificationService: service,
  ).scheduleAll(settings: const AppSettings());

  Future<Set<String?>> armed() async => {
    for (final r in await db.select(db.scheduledNotifications).get())
      r.equipmentId,
  };

  Future<EquipmentItem> setStatus(EquipmentItem item, EquipmentStatus status) =>
      equipment
          .updateEquipment(item.copyWith(status: status, isActive: false))
          .then((_) async => (await equipment.getEquipmentById(item.id))!);

  for (final status in [
    EquipmentStatus.notOwned,
    EquipmentStatus.retired,
    EquipmentStatus.sold,
    EquipmentStatus.wanted,
  ]) {
    test('the next run cancels what was armed before ${status.name}', () async {
      final mine = await cylinder('Mine');
      final shop = await cylinder('Shop');
      await scheduleAll();
      expect(await armed(), {mine.id, shop.id});
      final platformIds = {
        for (final r in await db.select(db.scheduledNotifications).get())
          if (r.equipmentId == shop.id) r.notificationId,
      };

      await setStatus(shop, status);
      await scheduleAll();

      expect(await armed(), {mine.id});
      expect(service.cancelled, containsAll(platformIds));
    });

    test('an update of a ${status.name} item only cancels', () async {
      final shop = await cylinder('Shop');
      await scheduleAll();
      final off = await setStatus(shop, status);
      service.reminderKinds.clear();

      await NotificationScheduler(
        notificationService: service,
      ).updateForEquipment(item: off, globalSettings: const AppSettings());

      expect(await armed(), isEmpty);
      expect(service.reminderKinds, isEmpty);
    });
  }

  test('bought, its reminders are armed', () async {
    final shop = await cylinder('Shop');
    await setStatus(shop, EquipmentStatus.notOwned);
    await scheduleAll();
    expect(await armed(), isEmpty);

    await equipment.updateEquipment(
      shop.copyWith(status: EquipmentStatus.active, isActive: true),
    );
    await NotificationScheduler(
      notificationService: service,
    ).updateForEquipment(
      item: (await equipment.getEquipmentById(shop.id))!,
      globalSettings: const AppSettings(),
    );
    expect(await armed(), {shop.id});
  });
}
