import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_kind_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_record_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/data/services/loaded_service_clocks.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// Rental gear has no service clocks (issue #5838): it is not the diver's
/// to maintain.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EquipmentRepository equipment;
  late ServiceScheduleRepository schedules;

  setUp(() async {
    await setUpTestDatabase();
    equipment = EquipmentRepository();
    schedules = ServiceScheduleRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<Map<String, List<ServiceClockStatus>>> clocksOf(
    List<EquipmentItem> items,
  ) async {
    final kinds = await ServiceKindRepository().getAllKinds();
    return evaluateServiceClocksForItems(
      items,
      kindsById: {for (final k in kinds) k.id: k},
      settings: const AppSettings(),
      schedules: schedules,
      records: ServiceRecordRepository(),
      equipment: equipment,
      now: DateTime.now(),
    );
  }

  test('a tank created as a rental stores its default clocks and shows none, '
      'so it has them once it is bought (#3326)', () async {
    final rental = await equipment.createEquipment(
      const EquipmentItem(
        id: '',
        name: 'Rental AL80',
        type: EquipmentType.tank,
        status: EquipmentStatus.rental,
      ),
    );

    final attached = await schedules.getSchedulesForEquipment(rental.id);
    expect(attached, isNotEmpty);
    expect((await clocksOf([rental]))[rental.id] ?? const [], isEmpty);

    final bought = rental.copyWith(status: EquipmentStatus.active);
    await equipment.updateEquipment(bought);
    expect((await clocksOf([bought]))[bought.id], hasLength(attached.length));
  });

  test('an item retyped as a fill card has no clocks (issue #6093)', () async {
    final item = await equipment.createEquipment(
      const EquipmentItem(id: '', name: 'Air card', type: EquipmentType.tank),
    );
    expect((await clocksOf([item]))[item.id], isNotEmpty);
    final card = item.copyWith(type: EquipmentType.fillCard);
    expect((await clocksOf([card]))[item.id] ?? const [], isEmpty);
  });

  test('an owned tank that becomes a rental keeps its schedules, shows no '
      'clocks, and gets them back when it is the diver\'s again', () async {
    final tank = await equipment.createEquipment(
      const EquipmentItem(id: '', name: 'AL80', type: EquipmentType.tank),
    );
    final attached = await schedules.getSchedulesForEquipment(tank.id);
    expect((await clocksOf([tank]))[tank.id], hasLength(attached.length));

    final rental = tank.copyWith(status: EquipmentStatus.rental);
    await equipment.updateEquipment(rental);

    expect((await clocksOf([rental]))[rental.id] ?? const [], isEmpty);
    expect(
      await schedules.getSchedulesForEquipment(tank.id),
      hasLength(attached.length),
      reason: 'nothing is deleted when an item becomes a rental',
    );

    final back = rental.copyWith(status: EquipmentStatus.active);
    await equipment.updateEquipment(back);
    expect((await clocksOf([back]))[back.id], hasLength(attached.length));
  });
}
