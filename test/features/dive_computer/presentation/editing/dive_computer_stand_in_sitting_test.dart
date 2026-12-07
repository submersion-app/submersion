import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_stand_in_sitting.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_database.dart';

/// The sidemount stand-in setting (issue #5484), held in the computer's gear
/// item sitting with the other computer settings.
void main() {
  const item = EquipmentItem(
    id: 'g1',
    name: 'G2 HUD',
    type: EquipmentType.computer,
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'G2 HUD', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<DiveComputer> computer() async =>
      (await DiveComputerRepository().getComputerById('c1'))!;

  test('the stored choice is off, Transmitter 1 real and left', () async {
    expect(storedStandInChoice(await computer()), (
      on: false,
      realSlot: 0,
      leftSlot: 0,
    ));
  });

  test(
    'turning it on is written with the Save, and offers the sweep',
    () async {
      final c1 = await computer();
      final session = EditSession(item);
      addTearDown(session.dispose);

      holdStandInChoice(
        session,
        computer: c1,
        next: (on: true, realSlot: 1, leftSlot: 0),
      );
      expect(session.changedCardIds, {'diveComputer'});
      expect(heldStandInChoice(session), (on: true, realSlot: 1, leftSlot: 0));
      expect(standInSweepOffer(session), (
        computerId: 'c1',
        setting: (realSlot: 1, leftSlot: 0),
      ));
      expect((await computer()).sidemountStandIn, isFalse);

      await session.runHeldWrites();

      expect((await computer()).standInSetting, (realSlot: 1, leftSlot: 0));
    },
  );

  test('back to stored releases the change', () async {
    final c1 = await computer();
    final session = EditSession(item);
    addTearDown(session.dispose);

    holdStandInChoice(
      session,
      computer: c1,
      next: (on: true, realSlot: 0, leftSlot: 0),
    );
    holdStandInChoice(session, computer: c1, next: storedStandInChoice(c1));

    expect(session.isDirty, isFalse);
    expect(heldStandInChoice(session), isNull);
    expect(standInSweepOffer(session), isNull);
  });

  test('changing a pick while it stays on offers no sweep', () async {
    await DiveComputerRepository().setSidemountStandIn(
      'c1',
      enabled: true,
      realSlot: 0,
      leftSlot: 0,
    );
    final c1 = await computer();
    final session = EditSession(item);
    addTearDown(session.dispose);

    holdStandInChoice(
      session,
      computer: c1,
      next: (on: true, realSlot: 0, leftSlot: 1),
    );

    expect(standInSweepOffer(session), isNull);
  });
}
