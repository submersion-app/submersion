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
    String? computerId,
    int? sourceIndex,
    bool legacySlot = false,
    String? roleSource,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: Value(diveId),
          o2Percent: Value(o2),
          startPressure: Value(start),
          tankOrder: Value(slot),
          sourceTankIndex: Value(legacySlot ? null : (sourceIndex ?? slot)),
          tankRole: Value(role),
          roleSource: Value(roleSource),
          computerId: Value(computerId),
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

  test(
    'a role marked as set by hand stays, even back gas (issue #5801)',
    () async {
      await dive('sm');
      await tank('sm1', 'sm', 0, 21, handSet: '["role"]');
      await tank('sm2', 'sm', 1, 22);

      await SidemountStandInSweep(db: db).apply('g2hud', setting);

      expect(await row('sm1'), (21.0, 'backGas', null));
      expect(await row('sm2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
    },
  );

  test('writes the pair onto the cylinders it read, not a row sharing their '
      'slot', () async {
    // A cylinder the diver added and moved to the top, on a dive whose rows
    // name no computer: its order is the reading's slot 0, but it has no
    // readings, so the rule's pair is the two transmitters.
    await dive('sm');
    await tank('added', 'sm', 0, 32, start: null, legacySlot: true);
    await tank('t1', 'sm', 1, 21, sourceIndex: 0);
    await tank('t2', 'sm', 2, 22, sourceIndex: 1);

    await SidemountStandInSweep(db: db).apply('g2hud', setting);

    expect(await row('added'), (32.0, 'backGas', null));
    expect(await row('t1'), (21.0, 'sidemountLeft', 'sidemountStandIn'));
    expect(await row('t2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
  });

  test('stamps each changed cylinder and its dive for sync, and only '
      'those', () async {
    await seedLog();

    await SidemountStandInSweep(db: db).apply('g2hud', setting);

    final clocks = await db
        .customSelect(
          "SELECT id, hlc FROM dive_tanks WHERE dive_id IN ('sm', 'deco')",
        )
        .get();
    expect(
      {
        for (final r in clocks)
          r.read<String>('id'): r.read<String?>('hlc') != null,
      },
      {'sm1': true, 'sm2': true, 'deco1': false, 'deco2': false},
    );
    final pending = await db
        .customSelect('SELECT entity_type, record_id FROM sync_records')
        .get();
    expect(
      {
        for (final r in pending)
          (r.read<String>('entity_type'), r.read<String>('record_id')),
      },
      {('diveTanks', 'sm1'), ('diveTanks', 'sm2'), ('dives', 'sm')},
    );
    final dive = await (db.select(
      db.dives,
    )..where((d) => d.id.equals('sm'))).getSingle();
    expect(dive.hlc, isNotNull);
    expect(dive.updatedAt, greaterThan(nowMs));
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

  // Review C1: a re-download onto a dive already in the log fixes that one
  // dive's stored cylinders, inside the download's own History entry.
  test(
    'applyToDive fixes one dive and opens no History entry of its own',
    () async {
      await seedLog();
      await dive('sm2');
      await tank('sm2a', 'sm2', 0, 21);
      await tank('sm2b', 'sm2', 1, 22);

      final changed = await SidemountStandInSweep(
        db: db,
      ).applyToDive('g2hud', 'sm2', setting);

      expect(changed, isTrue);
      expect(await row('sm2b'), (21.0, 'sidemountRight', 'sidemountStandIn'));
      // The other qualifying dive is left for the sweep.
      expect(await row('sm2'), (22.0, 'backGas', null));
      final ops = await (db.select(
        db.changeLogOperations,
      )..where((o) => o.label.equals(ChangeLogLabels.sidemountStandIn))).get();
      expect(ops, isEmpty);
    },
  );

  // Review I2: a cylinder the diver added in the editor is not one the
  // computer reported, so it neither blocks the pair nor joins it.
  test(
    'a cylinder the diver added beside the computer\'s pair is left out',
    () async {
      await dive('pony');
      await tank('p1', 'pony', 0, 21, computerId: 'g2hud');
      await tank('p2', 'pony', 1, 22, computerId: 'g2hud');
      await tank('p3', 'pony', 2, 21, legacySlot: true);

      expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 1);
      expect(await row('p2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
      expect(await row('p3'), (21.0, 'backGas', null));
    },
  );

  test('a cylinder the diver added in a failed transmitter\'s place is not '
      'made half a pair', () async {
    await dive('half');
    await tank('h1', 'half', 0, 21, computerId: 'g2hud');
    await tank('h2', 'half', 1, 21, legacySlot: true);

    expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 0);
    expect(await row('h2'), (21.0, 'backGas', null));
  });

  test('a row a reassignment left without a parsed tank is left out', () async {
    await dive('re');
    await tank('r1', 're', 0, 21, computerId: 'g2hud');
    await tank('r2', 're', 1, 22, computerId: 'g2hud');
    await tank('r3', 're', 2, 21, computerId: 'g2hud', sourceIndex: -1);

    expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 1);
    expect(await row('r3'), (21.0, 'backGas', null));
  });

  test(
    'a dive from before sources were tracked still counts by order',
    () async {
      await dive('legacy');
      await tank('l1', 'legacy', 0, 21, legacySlot: true);
      await tank('l2', 'legacy', 1, 22, legacySlot: true);

      expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 1);
      expect(await row('l2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
    },
  );

  // Review M2: the setting outranks a role read off the transmitter's name,
  // as on download and re-parse.
  test('a role read off the transmitter\'s name is replaced', () async {
    await dive('named');
    await tank(
      'n1',
      'named',
      0,
      21,
      role: 'stage',
      roleSource: 'transmitterName',
    );
    await tank('n2', 'named', 1, 22);

    await SidemountStandInSweep(db: db).apply('g2hud', setting);

    expect(await row('n1'), (21.0, 'sidemountLeft', 'sidemountStandIn'));
  });

  // Copilot review: a pressure series another computer wrote is not this
  // computer's reading.
  test('another computer\'s pressure series is not a reading', () async {
    await dive('cons');
    await tank('c1', 'cons', 0, 21, computerId: 'g2hud');
    await tank('c2', 'cons', 1, 22, computerId: 'g2hud', start: null);
    Future<void> series(String id, String computerId) => db.customStatement(
      'INSERT INTO tank_pressure_series (id, dive_id, tank_id, computer_id, '
      'sample_count, start_timestamp, end_timestamp, codec_version, samples, '
      'created_at, updated_at) VALUES (?, ?, ?, ?, 1, 0, 60, 1, X\'00\', 1, 1)',
      [id, 'cons', 'c2', computerId],
    );
    await series('s-other', 'other');

    expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 0);

    await series('s-own', 'g2hud');
    expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 1);
  });

  // Copilot review: pressures the diver typed for a transmitter that never
  // read are not the computer's readings.
  test('hand-entered pressures are not a reading', () async {
    await dive('typed');
    await tank('y1', 'typed', 0, 21, computerId: 'g2hud');
    await tank(
      'y2',
      'typed',
      1,
      22,
      computerId: 'g2hud',
      handSet: '["startPressure","endPressure"]',
    );

    expect(await SidemountStandInSweep(db: db).apply('g2hud', setting), 0);
    expect(await row('y2'), (22.0, 'backGas', null));
  });
}
