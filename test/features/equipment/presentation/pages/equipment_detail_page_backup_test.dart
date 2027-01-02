import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// The backup mark on a dive computer's gear item page (issue #6410): held
/// with the page's Save, with the removal of past extras as an operation of
/// its own.
void main() {
  final l = AppLocalizationsEn();
  final petrel = apex.copyWith(name: 'Petrel', type: EquipmentType.computer);
  const removePast = ValueKey('backup_remove_past');

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'D', 0, 0)",
    );
    await EquipmentRepository().createEquipment(petrel);
    await db.customStatement(
      "INSERT INTO dive_computers (id, diver_id, name, equipment_id, "
      "created_at, updated_at) VALUES ('c1', 'd1', 'Petrel', 'g1', 0, 0)",
    );
    // One dive merged before the computer was marked: its own extra gas.
    await db.customStatement(
      "INSERT INTO dive_computers (id, diver_id, name, created_at, "
      "updated_at) VALUES ('main', 'd1', 'Main', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dives (id, diver_id, dive_date_time, dive_mode, "
      "computer_id, notes, created_at, updated_at) VALUES "
      "('dv', 'd1', 0, 'ccr', 'main', '', 0, 0)",
    );
    for (final (index, (id, computer, o2, shared)) in const [
      ('t1', 'main', 21.0, '["c1"]'),
      ('t2', 'c1', 99.0, '[]'),
    ].indexed) {
      await db.customStatement(
        'INSERT INTO dive_tanks (id, dive_id, computer_id, o2_percent, '
        'shared_computer_ids, tank_role, tank_order, source_tank_index) '
        "VALUES (?, 'dv', ?, ?, ?, 'bailout', ?, ?)",
        [id, computer, o2, shared, index, index],
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
  }

  Future<void> openCard(WidgetTester tester, String title) async {
    final pencil = find.byTooltip(l.recordEdit_editCardTooltip(title));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  Future<List<String>> tankIds() async => [
    for (final row
        in await DatabaseService.instance.database
            .customSelect('SELECT id FROM dive_tanks ORDER BY id')
            .get())
      row.read<String>('id'),
  ];

  testWidgets('marking the computer is saved with the page', (tester) async {
    await pumpGearPage(tester, item: petrel);
    await unlock(tester);
    await openCard(tester, l.diveComputer_title);
    final mark = find.byKey(const ValueKey('dive_computer_backup'));
    await tester.ensureVisible(mark);
    await tester.tap(mark);
    await tester.pumpAndSettle();
    expect(find.byKey(removePast), findsNothing);

    await save(tester);

    expect(
      (await DiveComputerRepository().getComputerById('c1'))!.isBackup,
      isTrue,
    );
    expect(find.byKey(removePast), findsOneWidget);
    expect(await tankIds(), ['t1', 't2']);
  });

  testWidgets('removing past extras waits for the page to be unlocked', (
    tester,
  ) async {
    await DiveComputerRepository().setBackup('c1', true);
    await pumpGearPage(tester, item: petrel);
    await tester.ensureVisible(find.byKey(removePast));
    TextButton button() => tester.widget(find.byKey(removePast));
    expect(button().onPressed, isNull);
    expect(find.byTooltip(l.recordEdit_unlockToUseThis), findsWidgets);

    await unlock(tester);
    await tester.ensureVisible(find.byKey(removePast));
    await tester.tap(find.byKey(removePast));
    await tester.pumpAndSettle();
    expect(find.text(l.diveComputer_backup_count(1, 1)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup_remove_confirm')));
    await tester.pumpAndSettle();

    expect(await tankIds(), ['t1']);
  });
}
