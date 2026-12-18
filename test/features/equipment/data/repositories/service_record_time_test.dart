import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_record_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';

import '../../../../helpers/test_database.dart';

/// A service record's time of day (issue #5851) is written, read back by
/// every reader, edited and cleared, and orders the records of one day.
void main() {
  late ServiceRecordRepository records;
  final t0 = DateTime(2026, 11, 1);

  setUp(() async {
    await setUpTestDatabase();
    records = ServiceRecordRepository();
    await EquipmentRepository().createEquipment(
      const EquipmentItem(
        id: 'ccr',
        name: 'JJ',
        type: EquipmentType.rebreather,
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  ServiceRecord record(DateTime day, {int? time, DateTime? nextDue}) =>
      ServiceRecord(
        id: '',
        equipmentId: 'ccr',
        serviceCategory: ServiceCategory.cleaning,
        serviceKindId: 'scrubber-repack',
        serviceDate: day,
        serviceTimeMinutes: time,
        nextServiceDue: nextDue,
        createdAt: t0,
        updatedAt: t0,
      );

  test('the time is written and read back by every reader', () async {
    final now = DateTime.now();
    final created = await records.createRecord(
      record(
        DateTime(now.year, now.month, now.day),
        time: 750,
        nextDue: now.add(const Duration(days: 3)),
      ),
    );

    expect((await records.getRecordById(created.id))!.serviceTimeMinutes, 750);
    expect(
      (await records.getRecordsForEquipment('ccr')).single.serviceTimeMinutes,
      750,
    );
    // A raw SELECT * read maps the column by name.
    expect(
      (await records.getUpcomingServiceDue(7)).single.serviceTimeMinutes,
      750,
    );
  });

  test('an edit changes and clears the time', () async {
    final created = await records.createRecord(
      record(DateTime(2026, 6, 10), time: 750),
    );
    await records.updateRecord(created.copyWith(serviceTimeMinutes: 480));
    expect((await records.getRecordById(created.id))!.serviceTimeMinutes, 480);
    await records.updateRecord(created.copyWith(serviceTimeMinutes: null));
    expect((await records.getRecordById(created.id))!.serviceTimeMinutes, null);
  });

  test('on one day, the later time lists first and no time last', () async {
    final day = DateTime(2026, 6, 10);
    await records.createRecord(record(day));
    await records.createRecord(record(day, time: 480));
    await records.createRecord(record(day, time: 750));
    expect(
      [
        for (final r in await records.getRecordsForEquipment('ccr'))
          r.serviceTimeMinutes,
      ],
      [750, 480, null],
    );
  });
}
