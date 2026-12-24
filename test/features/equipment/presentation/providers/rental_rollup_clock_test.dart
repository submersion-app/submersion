import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

/// Rental gear in an assembly (issue #5838): a rental has no clocks of its
/// own, so it adds none to a rollup, while an owned part keeps its own.
void main() {
  final t0 = DateTime(2025, 1, 1);

  ServiceClockStatus overdue(String itemId) => ServiceClockStatus(
    schedule: ServiceSchedule(
      id: 's-$itemId',
      equipmentId: itemId,
      serviceKindId: 'regulator-service',
      createdAt: t0,
      updatedAt: t0,
    ),
    kind: ServiceKind(
      id: 'regulator-service',
      name: 'Regulator service',
      defaultIntervalDays: 365,
      isBuiltIn: true,
      createdAt: t0,
      updatedAt: t0,
    ),
    anchor: t0,
    dueDate: DateTime(2025, 6, 1),
    severity: ServiceClockSeverity.overdue,
    now: DateTime(2026, 1, 1),
  );

  EquipmentClocks clocks(
    String id,
    EquipmentStatus status,
    List<ServiceClockStatus> statuses,
  ) => (
    item: EquipmentItem(
      id: id,
      name: id,
      type: EquipmentType.regulator,
      status: status,
    ),
    statuses: statuses,
  );

  test('an owned part inside a rental keeps its clock; the rental only '
      'reports the part\'s', () {
    final rollup = rollUpClocks([
      clocks('rental-set', EquipmentStatus.rental, const []),
      clocks('own-stage', EquipmentStatus.active, [overdue('own-stage')]),
    ], (id) => id == 'rental-set' ? const ['own-stage'] : const []);

    expect(rollup['own-stage']!.ownerId, 'own-stage');
    expect(rollup['rental-set']!.ownerId, 'own-stage');
  });

  test('a rental part adds nothing to an owned assembly', () {
    final rollup = rollUpClocks([
      clocks('own-set', EquipmentStatus.active, const []),
      clocks('rental-stage', EquipmentStatus.rental, const []),
    ], (id) => id == 'own-set' ? const ['rental-stage'] : const []);

    expect(rollup.containsKey('own-set'), isFalse);
    expect(rollup.containsKey('rental-stage'), isFalse);
  });
}
