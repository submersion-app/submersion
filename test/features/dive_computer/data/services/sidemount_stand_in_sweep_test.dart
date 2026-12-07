import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_sweep.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5484: turning a computer's sidemount stand-in setting on offers to
/// fix the dives already downloaded from it, as one History entry.
void main() {
  late AppDatabase db;
  const setting = (realSlot: 0, leftSlot: 0);
  final nowMs = DateTime.utc(2026, 11, 20, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in const ['g2hud', 'other']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> dive(
    String id, {
    String computerId = 'g2hud',
    bool planned = false,
    String mode = 'oc',
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveDateTime: Value(nowMs),
          diveMode: Value(mode),
          computerId: Value(computerId),
          isPlanned: Value(planned),
          notes: const Value(''),
          createdAt: Value(nowMs),
          updatedAt: Value(nowMs),
        ),
      );

  Future<void> tank(
    String id,
    String diveId,
    int slot,
    double o2, {
    String role = 'backGas',
    double? start = 200,
    String? handSet,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: Value(diveId),
          o2Percent: Value(o2),
          startPressure: Value(start),
          tankOrder: Value(slot),
          sourceTankIndex: Value(slot),
          tankRole: Value(role),
          handSetFields: Value(handSet),
        ),
      );

  Future<(double, String, String?)> row(String id) async {
    final r = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals(id))).getSingle();
    return (r.o2Percent, r.tankRole, r.roleSource);
  }

  /// A qualifying dive, a deco dive, a single-cylinder dive and a qualifying
  /// dive from another computer.
  Future<void> seedLog() async {
    await dive('sm');
    await tank('sm1', 'sm', 0, 21);
    await tank('sm2', 'sm', 1, 22);
    await dive('deco');
    await tank('deco1', 'deco', 0, 21);
    await tank('deco2', 'deco', 1, 50);
    await dive('single');
    await tank('single1', 'single', 0, 21);
    await tank('single2', 'single', 1, 22, start: null);
    await dive('elsewhere', computerId: 'other');
    await tank('else1', 'elsewhere', 0, 21);
    await tank('else2', 'elsewhere', 1, 22);
  }

  test('counts only this computer\'s qualifying dives', () async {
    await seedLog();
    await dive('plan', planned: true);
    await tank('plan1', 'plan', 0, 21);
    await tank('plan2', 'plan', 1, 22);

    expect(
      await SidemountStandInSweep(db: db).countQualifying('g2hud', setting),
      1,
    );
  });

  test('fixes only the qualifying dive', () async {
    await seedLog();

    final changed = await SidemountStandInSweep(db: db).apply('g2hud', setting);

    expect(changed, 1);
    expect(await row('sm1'), (21.0, 'sidemountLeft', 'sidemountStandIn'));
    expect(await row('sm2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
    expect(await row('deco2'), (50.0, 'backGas', null));
    expect(await row('single2'), (22.0, 'backGas', null));
    expect(await row('else2'), (22.0, 'backGas', null));
  });

  test('a gas set by hand and a role the diver chose stay', () async {
    await dive('sm');
    await tank('sm1', 'sm', 0, 21, role: 'stage');
    await tank('sm2', 'sm', 1, 23, handSet: '["gasMix"]');

    await SidemountStandInSweep(db: db).apply('g2hud', setting);

    expect(await row('sm1'), (21.0, 'stage', null));
    expect(await row('sm2'), (23.0, 'sidemountRight', 'sidemountStandIn'));
  });

  test('is one History entry, and undoing it restores the cylinders', () async {
    await seedLog();

    await SidemountStandInSweep(db: db).apply('g2hud', setting);

    final ops = await (db.select(
      db.changeLogOperations,
    )..where((o) => o.label.equals(ChangeLogLabels.sidemountStandIn))).get();
    expect(ops, hasLength(1));

    final service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await service.execute(await service.planOperation(ops.single.id));

    expect(await row('sm1'), (21.0, 'backGas', null));
    expect(await row('sm2'), (22.0, 'backGas', null));
  });
}
