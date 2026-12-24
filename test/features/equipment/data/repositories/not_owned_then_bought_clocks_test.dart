import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_status_change.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Gear rented two years ago and bought today counts its service from the
/// purchase, not from the rental (issue #3326).
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test('clocks of a rental that was bought start at the purchase', () async {
    final repository = EquipmentRepository();
    final rental = await repository.createEquipment(
      const EquipmentItem(
        id: '',
        name: 'Shop reg',
        type: EquipmentType.regulator,
        status: EquipmentStatus.notOwned,
        isActive: false,
      ),
    );
    final now = DateTime.now();
    final rented = DateTime(now.year - 2, now.month, now.day);
    await (db.update(db.equipment)..where((t) => t.id.equals(rental.id))).write(
      EquipmentCompanion(createdAt: Value(rented.millisecondsSinceEpoch)),
    );
    final clocks = await ServiceScheduleRepository().getSchedulesForEquipment(
      rental.id,
    );
    expect(clocks, isNotEmpty, reason: 'a regulator gets a clock by itself');

    final session = EditSession(
      (await repository.getEquipmentById(rental.id))!,
    );
    addTearDown(session.dispose);
    setGearStatus(session, EquipmentStatus.active);
    await repository.updateEquipment(session.working);

    final container = ProviderContainer(
      overrides: (await getBaseOverrides()).cast(),
    );
    addTearDown(container.dispose);
    final statuses = await container.read(
      serviceClockStatusesProvider(rental.id).future,
    );
    expect(statuses, isNotEmpty);
    for (final status in statuses) {
      expect(status.severity, isNot(ServiceClockSeverity.overdue));
      final due = status.dueDate;
      if (due == null) continue;
      expect(
        due.isAfter(DateTime(now.year, now.month + 11, now.day)),
        isTrue,
        reason: 'due $due, counted from the rental rather than the purchase',
      );
    }
    expect(statuses.any((s) => s.dueDate != null), isTrue);
  });
}
