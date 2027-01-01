import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_owner_settings.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

/// Issue #5484: re-parsing a dive from a computer with the sidemount
/// stand-in setting on turns Air plus the EAN22 stand-in into an Air
/// sidemount pair, and with the setting off returns it whole to the
/// computer's gases. Roles and gases the diver set by hand stay.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 11, 20, 9).millisecondsSinceEpoch;

  Future<void> setStandIn(bool on) =>
      (db.update(db.diveComputers)..where((t) => t.id.equals('g2hud'))).write(
        DiveComputersCompanion(sidemountStandIn: Value(on)),
      );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            diveMode: const Value('oc'),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('g2hud'),
            name: const Value('Galileo G2 HUD'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('g2hud'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            rawData: Value(Uint8List.fromList(List.filled(64, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  /// The HUD's dive: 20 minutes on Air (Transmitter 1), 20 on the EAN22
  /// stand-in (Transmitter 2), then back to Air.
  pigeon.ParsedDive parse() {
    pigeon.ProfileSample minute(int m, int tank, double bar) =>
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: 20.0,
          pressureBar: bar,
          tankIndex: tank,
          tankPressuresBar: [bar],
          gasMixIndex: tank,
        );
    return pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 11,
      dateTimeDay: 20,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 20.0,
      avgDepthMeters: 18.0,
      durationSeconds: 3600,
      diveMode: 'oc',
      samples: [
        for (var m = 0; m < 20; m++) minute(m, 0, 200.0 - m * 2.5),
        for (var m = 20; m < 40; m++) minute(m, 1, 200.0 - (m - 20) * 2.5),
        for (var m = 40; m < 60; m++) minute(m, 0, 150.0 - (m - 40) * 2.5),
      ],
      tanks: [
        pigeon.TankInfo(
          index: 0,
          gasMixIndex: 0,
          startPressureBar: 200.0,
          endPressureBar: 100.0,
        ),
        pigeon.TankInfo(
          index: 1,
          gasMixIndex: 1,
          startPressureBar: 200.0,
          endPressureBar: 150.0,
        ),
      ],
      gasMixes: [
        pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
        pigeon.GasMix(index: 1, o2Percent: 22.0, hePercent: 0.0),
      ],
      events: const [],
    );
  }

  Future<void> store(
    String id,
    int index,
    double o2,
    String role, {
    String? roleSource,
    String? handSet,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: const Value('dive-1'),
          computerId: const Value('g2hud'),
          o2Percent: Value(o2),
          startPressure: const Value(200.0),
          tankOrder: Value(index),
          sourceTankIndex: Value(index),
          tankRole: Value(role),
          roleSource: Value(roleSource),
          handSetFields: Value(handSet),
        ),
      );

  Future<void> reparse() => ReparseService(db: db).applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-1',
    parsed: parse(),
    descriptorVendor: 'Uwatec',
    descriptorProduct: 'Galileo G2 HUD',
    descriptorModel: 0x22,
    libdivecomputerVersion: null,
  );

  Future<(double, String, String?)> row(String id) async {
    final r = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals(id))).getSingle();
    return (r.o2Percent, r.tankRole, r.roleSource);
  }

  test('setting on: a dive downloaded before it becomes an Air sidemount '
      'pair, both cylinders', () async {
    await setStandIn(true);
    await store('t1', 0, 21, 'backGas');
    await store('t2', 1, 22, 'backGas');

    await reparse();

    expect(await row('t1'), (21.0, 'sidemountLeft', 'sidemountStandIn'));
    expect(await row('t2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
  });

  test(
    'setting off: a swept dive returns whole to the computer\'s gases',
    () async {
      await store('t1', 0, 21, 'sidemountLeft', roleSource: 'sidemountStandIn');
      await store(
        't2',
        1,
        21,
        'sidemountRight',
        roleSource: 'sidemountStandIn',
      );

      await reparse();

      expect(await row('t1'), (21.0, 'backGas', null));
      expect(await row('t2'), (22.0, 'backGas', null));
    },
  );

  test('setting on: a role the diver chose stays', () async {
    await setStandIn(true);
    await store('t1', 0, 21, 'stage');
    await store('t2', 1, 22, 'backGas');

    await reparse();

    expect((await row('t1')).$2, 'stage');
    expect(await row('t2'), (21.0, 'sidemountRight', 'sidemountStandIn'));
  });

  test('setting on: a gas the diver set by hand stays', () async {
    await setStandIn(true);
    await store('t1', 0, 21, 'backGas');
    await store('t2', 1, 25, 'backGas', handSet: '["gasMix"]');

    await reparse();

    final t2 = await row('t2');
    expect(t2.$1, 25.0);
    expect(t2.$2, 'sidemountRight');
  });

  // Review round 1: the review dialog reads the parse as the re-parse
  // writes it, so a hand-set Air on the stand-in cylinder is not reported
  // as about to become EAN22.
  test('setting on: the preview reads the stand-in as the real gas', () async {
    await setStandIn(true);
    await store('t1', 0, 21, 'backGas');
    await store('t2', 1, 21, 'backGas', handSet: '["gasMix"]');

    final changes = await ReparseService(db: db).previewHandSetChanges(
      diveId: 'dive-1',
      sourceRowId: 'src-1',
      parsed: parse(),
      descriptorVendor: 'Uwatec',
    );

    expect(changes, isEmpty);
  });

  test(
    'setting off: the preview still reports the computer\'s EAN22',
    () async {
      await store('t1', 0, 21, 'backGas');
      await store('t2', 1, 21, 'backGas', handSet: '["gasMix"]');

      final changes = await ReparseService(db: db).previewHandSetChanges(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parse(),
        descriptorVendor: 'Uwatec',
      );

      expect(changes, hasLength(1));
    },
  );

  test('setting on: both cylinders of a pair the re-parse adds take the '
      'default tank, as a download fills them', () async {
    // The download fills from the default tank before the stand-in makes
    // the pair Sidemount Left and Right; the preset fills back gas only.
    await setStandIn(true);
    final al80 = TankPresetEntity(
      id: 'preset-al80',
      name: 'al80',
      displayName: 'AL80',
      volumeLiters: 11.1,
      workingPressureBar: 207,
      material: TankMaterial.aluminum,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final service = ReparseService(
      db: db,
      ownerSettingsLoader: (_) async =>
          ReparseOwnerSettings(defaultTankPresetLoader: () async => al80),
    );

    await service.applyParsedUpdate(
      diveId: 'dive-1',
      sourceRowId: 'src-1',
      parsed: parse(),
      descriptorVendor: 'Uwatec',
      descriptorProduct: 'Galileo G2 HUD',
      descriptorModel: 0x22,
      libdivecomputerVersion: null,
    );

    final added = await (db.select(
      db.diveTanks,
    )..orderBy([(t) => OrderingTerm(expression: t.tankOrder)])).get();
    expect(
      [for (final t in added) t.tankRole],
      ['sidemountLeft', 'sidemountRight'],
    );
    expect([for (final t in added) t.volume], [11.1, 11.1]);
    expect([for (final t in added) t.presetName], ['al80', 'al80']);
  });
}
