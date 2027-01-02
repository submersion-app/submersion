import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_backup_sitting.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_database.dart';

/// The backup mark (issue #6410), held in the computer's gear item sitting
/// with the other computer settings.
void main() {
  const item = EquipmentItem(
    id: 'g1',
    name: 'Petrel',
    type: EquipmentType.computer,
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'Petrel', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<DiveComputer> computer() async =>
      (await DiveComputerRepository().getComputerById('c1'))!;

  test('marking it is written with the Save', () async {
    final session = EditSession(item);
    addTearDown(session.dispose);
    expect(heldBackupMark(session), isNull);

    holdBackupMark(session, computer: await computer(), next: true);
    expect(session.changedCardIds, {'diveComputer'});
    expect(heldBackupMark(session), isTrue);
    expect((await computer()).isBackup, isFalse);

    await session.runHeldWrites();
    expect((await computer()).isBackup, isTrue);
  });

  test('back to the stored mark releases the change', () async {
    final c1 = await computer();
    final session = EditSession(item);
    addTearDown(session.dispose);

    holdBackupMark(session, computer: c1, next: true);
    holdBackupMark(session, computer: c1, next: false);

    expect(heldBackupMark(session), isNull);
    expect(session.changedCardIds, isEmpty);
  });

  test('a disposed sitting holds nothing', () async {
    final c1 = await computer();
    final session = EditSession(item)..dispose();

    holdBackupMark(session, computer: c1, next: true);
    expect(heldBackupMark(session), isNull);
  });
}
