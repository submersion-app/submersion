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

/// The sidemount stand-in setting on a dive computer's gear item page (issue
/// #5484): held with the page's Save, then the computer's past dives are
/// offered the fix, as is "Apply to past dives" once the setting is saved.
void main() {
  final l = AppLocalizationsEn();
  final hud = apex.copyWith(name: 'G2 HUD', type: EquipmentType.computer);
  final computerCard = l.diveComputer_title;

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'D', 0, 0)",
    );
    await EquipmentRepository().createEquipment(hud);
    await db.customStatement(
      "INSERT INTO dive_computers (id, diver_id, name, equipment_id, "
      "created_at, updated_at) VALUES ('c1', 'd1', 'G2 HUD', 'g1', 0, 0)",
    );
    // One dive downloaded before the setting: Air and the EAN22 stand-in.
    await db.customStatement(
      "INSERT INTO dives (id, diver_id, dive_date_time, dive_mode, "
      "computer_id, notes, created_at, updated_at) VALUES "
      "('dv', 'd1', 0, 'oc', 'c1', '', 0, 0)",
    );
    for (final (id, slot, o2) in const [('t1', 0, 21.0), ('t2', 1, 22.0)]) {
      await db.customStatement(
        'INSERT INTO dive_tanks (id, dive_id, computer_id, o2_percent, '
        'start_pressure, tank_order, source_tank_index, tank_role) VALUES '
        "(?, 'dv', 'c1', ?, 200, ?, ?, 'backGas')",
        [id, o2, slot, slot],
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

  Future<double> standInMix() async {
    final row = await DatabaseService.instance.database
        .customSelect("SELECT o2_percent FROM dive_tanks WHERE id = 't2'")
        .getSingle();
    return row.read<double>('o2_percent');
  }

  testWidgets('turning the setting on is saved, then fixes past dives on '
      'Fix', (tester) async {
    await pumpGearPage(tester, item: hud);
    await unlock(tester);
    await openCard(tester, computerCard);
    final standIn = find.byKey(const ValueKey('dive_computer_stand_in'));
    await tester.ensureVisible(standIn);
    await tester.tap(standIn);
    await tester.pumpAndSettle();

    await save(tester);

    expect(
      (await DiveComputerRepository().getComputerById('c1'))!.standInSetting,
      (realSlot: 0, leftSlot: 0),
    );
    expect(find.text(l.diveComputer_standIn_offerBody(1)), findsOneWidget);
    await tester.tap(find.text(l.diveComputer_standIn_fix));
    await tester.pumpAndSettle();
    expect(await standInMix(), 21.0);
    expect(find.text(l.diveComputer_standIn_fixed(1)), findsOneWidget);
  });

  testWidgets('Apply to past dives offers the fix for the saved setting', (
    tester,
  ) async {
    await DiveComputerRepository().setSidemountStandIn(
      'c1',
      enabled: true,
      realSlot: 0,
      leftSlot: 0,
    );
    await pumpGearPage(tester, item: hud);
    await unlock(tester);

    final apply = find.byKey(const ValueKey('stand_in_apply_past'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.diveComputer_standIn_notNow));
    await tester.pumpAndSettle();

    expect(await standInMix(), 22.0);
  });
}
