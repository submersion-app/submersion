import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/notifications/data/repositories/scheduled_notification_repository.dart';

import '../../../../helpers/test_database.dart';

void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  test('a reminder recorded twice still counts as scheduled', () async {
    // The background refresh and the open app can both record the same one.
    // Read as not scheduled, it would gain a row on every later run.
    final item = await EquipmentRepository().createEquipment(
      const EquipmentItem(id: '', name: 'Reg', type: EquipmentType.regulator),
    );
    final repository = ScheduledNotificationRepository();
    final date = DateTime(2030, 5, 1, 9);
    Future<bool> isScheduled() => repository.isScheduled(
      equipmentId: item.id,
      reminderDaysBefore: 7,
      scheduledDate: date,
      scheduleId: 'clock',
    );
    expect(await isScheduled(), isFalse);

    for (var i = 0; i < 2; i++) {
      await repository.recordScheduled(
        equipmentId: item.id,
        scheduledDate: date,
        reminderDaysBefore: 7,
        notificationId: 1,
        scheduleId: 'clock',
      );
    }

    expect(await isScheduled(), isTrue);
  });
}
