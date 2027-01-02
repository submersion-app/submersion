import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide DiveCenter;
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/data/services/bulk_equipment_type_service.dart';
import 'package:submersion/features/equipment/data/services/other_gear_retype_service.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/bulk_equipment_type_change.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';

import '../../../../helpers/test_database.dart';

/// Fails the attribute save of the item named "Broken": its row is already
/// written by then, so only the savepoint can take it back.
class _FailingRepository extends EquipmentRepository {
  String? failingId;
  String? unreadableId;

  @override
  Future<EquipmentItem?> getEquipmentById(String id) {
    if (id == unreadableId) throw StateError('row cannot be read');
    return super.getEquipmentById(id);
  }

  @override
  Future<List<EquipmentAttribute>> saveAttributes(
    String equipmentId,
    List<EquipmentAttribute> desired, {
    bool preserveSystem = true,
  }) {
    if (equipmentId == failingId) throw StateError('attributes failed');
    return super.saveAttributes(
      equipmentId,
      desired,
      preserveSystem: preserveSystem,
    );
  }
}

void main() {
  late AppDatabase db;
  late _FailingRepository repo;
  late BulkEquipmentTypeService service;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = _FailingRepository();
    service = BulkEquipmentTypeService(repo);
  });
  tearDown(tearDownTestDatabase);

  Future<EquipmentItem> add(
    String name, {
    EquipmentType type = EquipmentType.other,
    String? parentId,
    List<EquipmentAttribute> attributes = const [],
  }) => repo.createEquipment(
    EquipmentItem(
      id: '',
      name: name,
      type: type,
      parentEquipmentId: parentId,
      attributes: attributes,
    ),
  );

  Future<BulkEquipmentTypeChange> change(
    List<EquipmentItem> items,
    EquipmentType type, {
    List<EquipmentItem> active = const [],
  }) => service.apply(
    ids: [for (final item in items) item.id],
    type: type,
    retyped: (item, saved) => gearItemRetyped(item, type, [
      for (final host in active)
        saved.contains(host.id) ? host.copyWith(type: type) : host,
    ]),
  );

  Future<EquipmentItem> stored(EquipmentItem item) async =>
      (await repo.getEquipmentById(item.id))!;

  test('gives every item the type and counts only what changed', () async {
    final a = await add('Glide 2000');
    final b = await add('Flossen', type: EquipmentType.boots);
    final c = await add('Jet Fins', type: EquipmentType.fins);

    final result = await change([a, b, c], EquipmentType.fins);

    expect(result.receipt.retyped.map((r) => r.id), [a.id, b.id]);
    expect(result.locked, 0);
    expect(result.receipt.failed, 0);
    for (final item in [a, b, c]) {
      expect((await stored(item)).type, EquipmentType.fins);
    }
  });

  test('leaves out the item of a connected dive computer', () async {
    final computer = await add('Perdix', type: EquipmentType.computer);
    final fins = await add('Glide 2000');
    await db.customStatement(
      'INSERT INTO dive_computers (id, name, equipment_id, created_at, '
      "updated_at) VALUES ('c1', 'Perdix', '${computer.id}', 0, 0)",
    );

    final result = await change([computer, fins], EquipmentType.fins);

    expect(result.locked, 1);
    expect(result.receipt.retyped.single.id, fins.id);
    expect((await stored(computer)).type, EquipmentType.computer);
  });

  test('keeps what the new type has and drops the rest, and Undo brings it '
      'back', () async {
    final suit = await add(
      'Old suit',
      type: EquipmentType.wetsuit,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: '',
          key: EquipmentAttrKeys.size,
          valueText: 'L',
        ),
        EquipmentAttribute.curated(
          equipmentId: '',
          key: EquipmentAttrKeys.thicknessMm,
          valueText: '5',
          valueNum: 5,
        ),
      ],
    );

    final result = await change([suit], EquipmentType.fins);
    expect((await stored(suit)).attributes.map((a) => a.key), [
      EquipmentAttrKeys.size,
    ]);

    final undone = await OtherGearRetypeService(repo).undo(result.receipt);
    expect(undone.restored, 1);
    final back = await stored(suit);
    expect(back.type, EquipmentType.wetsuit);
    expect(
      back.attributes.map((a) => a.key),
      unorderedEquals([EquipmentAttrKeys.size, EquipmentAttrKeys.thicknessMm]),
    );
  });

  test('takes a battery off its host when it stops being one', () async {
    final light = await add('Torch', type: EquipmentType.light);
    final battery = await add(
      'Cell pack',
      type: EquipmentType.battery,
      parentId: light.id,
    );

    await change([battery], EquipmentType.fins, active: [light]);

    expect((await stored(battery)).parentEquipmentId, isNull);
  });

  test('takes a cell off a host retyped with it', () async {
    final light = await add('Torch', type: EquipmentType.light);
    final battery = await add(
      'Cell pack',
      type: EquipmentType.battery,
      parentId: light.id,
    );

    await change([light, battery], EquipmentType.fins, active: [light]);

    expect((await stored(battery)).parentEquipmentId, isNull);
  });

  test('keeps a cell on a host whose own change failed', () async {
    final rebreather = await add('JJ', type: EquipmentType.rebreather);
    final battery = await add(
      'Cell pack',
      type: EquipmentType.battery,
      parentId: rebreather.id,
    );
    repo.failingId = rebreather.id;

    // The fitted item first: the order of the selection must not matter.
    final result = await change(
      [battery, rebreather],
      EquipmentType.o2Cell,
      active: [rebreather],
    );

    expect(result.receipt.failed, 1);
    expect((await stored(rebreather)).type, EquipmentType.rebreather);
    final cell = await stored(battery);
    expect(cell.type, EquipmentType.o2Cell);
    expect(cell.parentEquipmentId, rebreather.id);
  });

  group('a selected battery whose host becomes a battery', () {
    late EquipmentItem light;
    late EquipmentItem battery;
    late BulkEquipmentTypeChange result;

    setUp(() async {
      light = await add('Torch', type: EquipmentType.light);
      battery = await add(
        'Cell pack',
        type: EquipmentType.battery,
        parentId: light.id,
      );
      result = await change(
        [battery, light],
        EquipmentType.battery,
        active: [light],
      );
    });

    test('comes off it without counting as retyped', () async {
      expect((await stored(battery)).parentEquipmentId, isNull);
      expect(result.receipt.retyped.single.id, light.id);
      expect(result.receipt.detached.single.id, battery.id);
    });

    test('goes back on it with Undo', () async {
      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 2);
      expect((await stored(light)).type, EquipmentType.light);
      expect((await stored(battery)).parentEquipmentId, light.id);
    });

    test('stays off it when Undo leaves the host alone', () async {
      await repo.updateEquipment(
        (await stored(light)).copyWith(notes: 'edited since'),
      );

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.skipped, 2);
      expect((await stored(battery)).parentEquipmentId, isNull);
    });
  });

  group('Undo of a battery that stopped being one', () {
    late EquipmentItem light;
    late EquipmentItem battery;

    setUp(() async {
      light = await add('Torch', type: EquipmentType.light);
      battery = await add(
        'Cell pack',
        type: EquipmentType.battery,
        parentId: light.id,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: '',
            key: 'battery_type',
            valueText: 'lithium_ion',
          ),
        ],
      );
    });

    test('puts it back on a host that was not in the change', () async {
      final result = await change(
        [battery],
        EquipmentType.fins,
        active: [light],
      );

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 1);
      expect((await stored(battery)).parentEquipmentId, light.id);
    });

    test('puts it back on a host that got its type back too', () async {
      final result = await change(
        [battery, light],
        EquipmentType.fins,
        active: [light],
      );

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 2);
      expect((await stored(light)).type, EquipmentType.light);
      expect((await stored(battery)).parentEquipmentId, light.id);
    });

    test('leaves it off a host that kept the new type', () async {
      final result = await change(
        [battery, light],
        EquipmentType.fins,
        active: [light],
      );
      await repo.updateEquipment(
        (await stored(light)).copyWith(notes: 'edited since'),
      );

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 1);
      expect(undone.skipped, 1);
      expect((await stored(light)).type, EquipmentType.fins);
      final back = await stored(battery);
      expect(back.type, EquipmentType.battery);
      expect(back.parentEquipmentId, isNull);
    });

    test('leaves it off a host given another type since', () async {
      final result = await change(
        [battery],
        EquipmentType.fins,
        active: [light],
      );
      await repo.updateEquipment(
        (await stored(light)).copyWith(type: EquipmentType.fins),
      );

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 1);
      final back = await stored(battery);
      expect(back.type, EquipmentType.battery);
      expect(back.parentEquipmentId, isNull);
    });

    test('puts it back on a host only edited since', () async {
      final result = await change(
        [battery],
        EquipmentType.fins,
        active: [light],
      );
      await repo.updateEquipment(
        (await stored(light)).copyWith(notes: 'edited since'),
      );

      await OtherGearRetypeService(repo).undo(result.receipt);

      expect((await stored(battery)).parentEquipmentId, light.id);
    });

    test('brings it back without a host deleted since', () async {
      final result = await change(
        [battery],
        EquipmentType.fins,
        active: [light],
      );
      await repo.deleteEquipment(light.id);

      final undone = await OtherGearRetypeService(repo).undo(result.receipt);

      expect(undone.restored, 1);
      expect(undone.failed, 0);
      final back = await stored(battery);
      expect(back.type, EquipmentType.battery);
      expect(back.parentEquipmentId, isNull);
      expect(back.attrText('battery_type'), 'lithium_ion');
    });
  });

  group('service clocks', () {
    final inspected = DateTime(2024, 1, 15);
    final schedules = ServiceScheduleRepository();

    Future<EquipmentItem> addTank() => add(
      'Tank',
      type: EquipmentType.tank,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: '',
          key: EquipmentAttrKeys.lastVisualInspection,
          valueNum: inspected.millisecondsSinceEpoch.toDouble(),
        ),
      ],
    );

    Future<ServiceSchedule> vip(EquipmentItem tank) async =>
        (await schedules.getSchedulesForEquipment(
          tank.id,
        )).firstWhere((s) => s.serviceKindId == 'vip');

    test('get back the baseline the change took, as it was', () async {
      final tank = await addTank();
      final before = await vip(tank);
      expect(before.anchorDate, inspected);

      final result = await change([tank], EquipmentType.other);
      expect((await vip(tank)).anchorDate, isNull);

      await OtherGearRetypeService(repo).undo(result.receipt);
      final after = await vip(tank);
      expect(after.anchorDate, before.anchorDate);
      expect(after.anchorSetAt, before.anchorSetAt);
    });

    test('get the baseline back when only the interval changed since, and '
        'keep the interval', () async {
      final tank = await addTank();
      final before = await vip(tank);
      final result = await change([tank], EquipmentType.other);
      await schedules.updateSchedule(
        (await vip(tank)).copyWith(intervalDays: 200),
      );

      await OtherGearRetypeService(repo).undo(result.receipt);

      final after = await vip(tank);
      expect(after.anchorDate, inspected);
      expect(after.anchorSetAt, before.anchorSetAt);
      expect(after.intervalDays, 200);
    });

    test('keep a baseline set since the change', () async {
      final tank = await addTank();
      final result = await change([tank], EquipmentType.other);
      final moved = DateTime(2026, 6, 1);
      await schedules.updateSchedule(
        (await vip(tank)).withBaseline(moved, now: moved, picked: true),
      );

      await OtherGearRetypeService(repo).undo(result.receipt);

      expect((await vip(tank)).anchorDate, moved);
    });

    test('keep a baseline the diver had moved', () async {
      final tank = await addTank();
      final moved = DateTime(2026, 6, 1);
      await schedules.updateSchedule(
        (await vip(tank)).withBaseline(moved, now: moved, picked: true),
      );

      final result = await change([tank], EquipmentType.other);
      await OtherGearRetypeService(repo).undo(result.receipt);

      expect((await vip(tank)).anchorDate, moved);
    });
  });

  test('Undo keeps the link to a seller renamed since', () async {
    final now = DateTime(2026);
    final shop = await DiveCenterRepository().createDiveCenter(
      DiveCenter(id: '', name: 'Blue Reef', createdAt: now, updatedAt: now),
    );
    final item = await repo.createEquipment(
      EquipmentItem(
        id: '',
        name: 'Regulator',
        type: EquipmentType.other,
        sellerDiveCenterId: shop.id,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: '',
            key: EquipmentAttrKeys.retailer,
            valueText: 'Blue Reef',
          ),
        ],
      ),
    );
    await DiveCenterRepository().updateDiveCenter(
      shop.copyWith(name: 'Blue Reef Diving'),
    );

    final result = await change([item], EquipmentType.regulator);
    final undone = await OtherGearRetypeService(repo).undo(result.receipt);

    expect(undone.restored, 1);
    final back = await stored(item);
    expect(back.type, EquipmentType.other);
    expect(back.sellerDiveCenterId, shop.id);
    expect(back.retailer, 'Blue Reef Diving');
  });

  test('tells sync once, after everything is written', () async {
    final a = await add('A');
    final b = await add('B');
    var notices = 0;
    final listening = SyncEventBus.changes.listen((_) => notices++);
    await change([a, b], EquipmentType.fins);
    await pumpEventQueue();
    await listening.cancel();
    expect(notices, 1);
  });

  test('one failure is rolled back whole and does not stop the rest', () async {
    final broken = await add('Broken');
    final fine = await add('Fine');
    repo.failingId = broken.id;

    final result = await change([broken, fine], EquipmentType.fins);

    expect(result.receipt.failed, 1);
    expect(result.receipt.retyped.single.id, fine.id);
    expect((await stored(broken)).type, EquipmentType.other);
    expect((await stored(fine)).type, EquipmentType.fins);
  });

  test('an item that cannot be read does not stop the rest', () async {
    final broken = await add('Broken');
    final fine = await add('Fine');
    repo.unreadableId = broken.id;

    final result = await change([broken, fine], EquipmentType.fins);

    expect(result.receipt.failed, 1);
    expect(result.receipt.retyped, hasLength(1));
    expect((await stored(fine)).type, EquipmentType.fins);
  });

  test('an item deleted meanwhile is passed over', () async {
    final gone = await add('Gone');
    await repo.deleteEquipment(gone.id);

    final result = await change([gone], EquipmentType.fins);

    expect(result.receipt.retyped, isEmpty);
    expect(result.receipt.failed, 0);
    expect(result.missing, 1);
  });

  test('an item that had the type is not counted as missing', () async {
    final fins = await add('Jet Fins', type: EquipmentType.fins);

    final result = await change([fins], EquipmentType.fins);

    expect(result.missing, 0);
  });
}
