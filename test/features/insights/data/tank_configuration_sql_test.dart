import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/services/tank_source_index.dart';
import 'package:submersion/features/insights/data/tank_configuration_sql.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration_classifier.dart';

import '../../../helpers/test_database.dart';

/// One seeded cylinder, as it is stored.
class _Tank {
  const _Tank(
    this.role, {
    this.o2 = 21,
    this.he = 0,
    this.volume,
    this.start,
    this.end,
    this.name,
    this.preset,
    this.computerId,
    this.sourceId,
    this.shared,
    this.sourceTankIndex,
    this.serial,
  });

  final String role;
  final double o2;
  final double he;
  final double? volume;
  final double? start;
  final double? end;
  final String? name;
  final String? preset;
  final String? computerId;
  final String? sourceId;
  final String? shared;
  final int? sourceTankIndex;
  final String? serial;
}

/// Issue #3804: the classifier reached through its SQL functions gives what
/// the classifier gives, so the chart and the filters cannot disagree.
void main() {
  late AppDatabase db;
  const now = 1700000000000;

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDive(String id, {String mode = 'oc'}) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveMode: Value(mode),
          diveDateTime: const Value(now),
          createdAt: const Value(now),
          updatedAt: const Value(now),
        ),
      );

  Future<void> insertTank(String id, String diveId, int order, _Tank t) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: Value(diveId),
          tankRole: Value(t.role),
          o2Percent: Value(t.o2),
          hePercent: Value(t.he),
          volume: Value(t.volume),
          startPressure: Value(t.start),
          endPressure: Value(t.end),
          tankName: Value(t.name),
          presetName: Value(t.preset),
          tankOrder: Value(order),
          computerId: Value(t.computerId),
          sourceId: Value(t.sourceId),
          sharedComputerIds: Value(t.shared),
          sourceTankIndex: Value(t.sourceTankIndex),
          transmitterSerial: Value(t.serial),
        ),
      );

  Future<void> insertProfile(String diveId) =>
      ProfileSeriesRepository().insertSeries(
        diveId: diveId,
        samples: [
          const ProfileSample(timestamp: 0, depth: 0),
          const ProfileSample(timestamp: 2400, depth: 20),
        ],
        now: 0,
      );

  Future<void> insertSwitch(String diveId, String tankId, int at) => db
      .into(db.gasSwitches)
      .insert(
        GasSwitchesCompanion(
          id: Value('$diveId-sw-$at'),
          diveId: Value(diveId),
          tankId: Value(tankId),
          timestamp: Value(at),
          createdAt: const Value(now),
        ),
      );

  Future<void> insertComputer(String id) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion(
          id: Value(id),
          name: Value(id),
          createdAt: const Value(now),
          updatedAt: const Value(now),
        ),
      );

  Future<void> insertSource(
    String id,
    String diveId,
    String computerId, {
    bool primary = true,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: Value(id),
          diveId: Value(diveId),
          computerId: Value(computerId),
          isPrimary: Value(primary),
          importedAt: Value(DateTime.utc(2024)),
          createdAt: Value(DateTime.utc(2024)),
        ),
      );

  Future<TankConfigurationResult> viaSql(String diveId) async {
    final row = await db
        .customSelect(
          'SELECT ${tankConfigBaseSql('d')} AS base, '
          '${tankConfigSummarySql('d')} AS summary '
          'FROM dives d WHERE d.id = ?',
          variables: [Variable(diveId)],
        )
        .getSingle();
    final summary = decodeTankConfigSummary(row.read<String>('summary'));
    expect(row.read<String>('base'), summary.base.name);
    return summary;
  }

  /// Seeds a dive and asserts SQL and the classifier both give the answer.
  Future<void> expectClassified(
    String id,
    List<_Tank> tanks, {
    required TankBaseConfiguration base,
    Set<TankConfigurationExtra> extras = const {},
    String mode = 'oc',
    bool profile = false,
    List<(int, int)> switches = const [],
    bool sidemountRebreather = false,
    Future<void> Function()? gear,
  }) async {
    await insertDive(id, mode: mode);
    await gear?.call();
    for (final (i, t) in tanks.indexed) {
      await insertTank('$id-$i', id, i, t);
    }
    if (profile) await insertProfile(id);
    for (final (tank, at) in switches) {
      await insertSwitch(id, '$id-$tank', at);
    }

    final direct = classifyTankConfiguration(
      TankConfigurationDive(
        diveMode: DiveMode.values.asNameMap()[mode] ?? DiveMode.oc,
        tanks: [
          for (final (i, t) in tanks.indexed)
            domain.DiveTank(
              id: '$id-$i',
              name: t.name,
              presetName: t.preset,
              volume: t.volume,
              startPressure: t.start,
              endPressure: t.end,
              gasMix: domain.GasMix(o2: t.o2, he: t.he),
              role: TankRole.values.asNameMap()[t.role] ?? TankRole.backGas,
              order: i,
              computerId: t.computerId,
              sourceTankIndex: t.sourceTankIndex,
            ),
        ],
        gasSwitches: [
          for (final (tank, at) in switches)
            (tankId: '$id-$tank', timestamp: at),
        ],
        hasProfile: profile,
        hasSidemountRebreather: sidemountRebreather,
      ),
    );
    expect(direct.base, base, reason: 'classifier, base');
    expect(direct.extras, extras, reason: 'classifier, extras');
    final sql = await viaSql(id);
    expect(sql.base, base, reason: 'SQL, base');
    expect(sql.extras, extras, reason: 'SQL, extras');
  }

  // Issue #5785: the linked rebreather item's mount, read the way the gear
  // figure reads it.
  group('sidemount rebreather (issue #5785)', () {
    Future<void> insertEquipment(
      String id, {
      String type = 'rebreather',
      String? parent,
    }) => db
        .into(db.equipment)
        .insert(
          EquipmentCompanion(
            id: Value(id),
            name: Value(id),
            type: Value(type),
            parentEquipmentId: Value(parent),
            createdAt: const Value(now),
            updatedAt: const Value(now),
          ),
        );

    Future<void> insertMount(
      String equipmentId,
      String value, {
      bool custom = false,
    }) => db
        .into(db.equipmentAttributes)
        .insert(
          EquipmentAttributesCompanion(
            id: Value('attr_${equipmentId}_$custom'),
            equipmentId: Value(equipmentId),
            attrKey: const Value('mount_configuration'),
            isCustom: Value(custom),
            valueText: Value(value),
            createdAt: const Value(now),
            updatedAt: const Value(now),
          ),
        );

    Future<void> linkGear(String diveId, String equipmentId, {String? via}) =>
        db
            .into(db.diveEquipment)
            .insert(
              DiveEquipmentCompanion(
                diveId: Value(diveId),
                equipmentId: Value(equipmentId),
                viaEquipmentId: Value(via),
              ),
            );

    /// Classifies a dive with no gear yet, then links [gear] and classifies
    /// it again, so each case proves the link is what moved it.
    Future<TankConfigurationResult> afterLinking(
      String diveId,
      Future<void> Function() gear,
    ) async {
      await gear();
      return viaSql(diveId);
    }

    test('ccr dive with a sidemount rebreather linked', () async {
      await insertEquipment('r');
      await insertMount('r', 'sidemount');
      await expectClassified(
        'a',
        const [_Tank('diluent'), _Tank('oxygenSupply', o2: 100)],
        mode: 'ccr',
        sidemountRebreather: true,
        gear: () => linkGear('a', 'r'),
        base: TankBaseConfiguration.sidemountRebreather,
      );
    });

    test('back mounted rebreather stays rebreather', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('r');
      await insertMount('r', 'back');
      final r = await afterLinking('a', () => linkGear('a', 'r'));
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('a sidemount link moves a rebreather dive', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('r');
      await insertMount('r', 'sidemount');
      final r = await afterLinking('a', () => linkGear('a', 'r'));
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test(
      'back and sidemount rebreathers count as sidemount rebreather',
      () async {
        await expectClassified(
          'a',
          const [_Tank('diluent')],
          mode: 'scr',
          base: TankBaseConfiguration.rebreather,
        );
        await insertEquipment('back');
        await insertMount('back', 'back');
        await insertEquipment('side');
        await insertMount('side', 'sidemount');
        final r = await afterLinking('a', () async {
          await linkGear('a', 'back');
          await linkGear('a', 'side');
        });
        expect(r.base, TankBaseConfiguration.sidemountRebreather);
      },
    );

    test('custom attribute row does not count', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('r');
      await insertMount('r', 'sidemount', custom: true);
      final r = await afterLinking('a', () => linkGear('a', 'r'));
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('assembly part does not count', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('rig', type: 'other');
      await insertEquipment('r');
      await insertMount('r', 'sidemount');
      final r = await afterLinking('a', () async {
        await linkGear('a', 'rig');
        await linkGear('a', 'r', via: 'rig');
      });
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    // The dive figure does not read "installed in", so neither does this.
    test('installed child linked to the dive counts', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('host', type: 'other');
      await insertEquipment('r', parent: 'host');
      await insertMount('r', 'sidemount');
      final r = await afterLinking('a', () => linkGear('a', 'r'));
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    // An assembly part whose assembly is not on the dive is promoted to
    // the top level, as GearTree places it for the dive figure.
    test('orphaned assembly part counts', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('rig', type: 'other');
      await insertEquipment('r');
      await insertMount('r', 'sidemount');
      final r = await afterLinking('a', () => linkGear('a', 'r', via: 'rig'));
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test('a mount changed on a linked item reclassifies the dive', () async {
      await insertEquipment('r');
      await insertMount('r', 'back');
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        gear: () => linkGear('a', 'r'),
        base: TankBaseConfiguration.rebreather,
      );
      await db.customStatement(
        "UPDATE equipment_attributes SET value_text = 'sidemount' "
        "WHERE equipment_id = 'r'",
      );
      final r = await viaSql('a');
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test('another type with a sidemount mount does not count', () async {
      await expectClassified(
        'a',
        const [_Tank('diluent')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
      await insertEquipment('w', type: 'bcd');
      await insertMount('w', 'sidemount');
      final r = await afterLinking('a', () => linkGear('a', 'w'));
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('oc dive with item stays single', () async {
      await expectClassified('a', const [
        _Tank('backGas'),
      ], base: TankBaseConfiguration.singleBackmount);
      await insertEquipment('r');
      await insertMount('r', 'sidemount');
      final r = await afterLinking('a', () => linkGear('a', 'r'));
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('kTankConfigurationTables lists the equipment tables', () {
      expect(
        kTankConfigurationTables,
        containsAll(['dive_equipment', 'equipment', 'equipment_attributes']),
      );
    });
  });

  group('bases', () {
    test('rebreather by dive mode', () async {
      await expectClassified(
        'a',
        const [_Tank('backGas')],
        mode: 'ccr',
        base: TankBaseConfiguration.rebreather,
      );
    });

    test('rebreather by diluent role', () async {
      await expectClassified('a', const [
        _Tank('diluent'),
      ], base: TankBaseConfiguration.rebreather);
    });

    test('sidemount', () async {
      await expectClassified('a', const [
        _Tank('sidemountLeft'),
        _Tank('sidemountRight'),
      ], base: TankBaseConfiguration.sidemount);
    });

    test('twin by a twin set role', () async {
      await expectClassified('a', const [
        _Tank('twinSet', volume: 24),
      ], base: TankBaseConfiguration.twinBackmount);
    });

    test('a matched pair of back gas on one gas is single backmount', () async {
      await expectClassified('a', const [
        _Tank('backGas', volume: 12),
        _Tank('backGas', volume: 12),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('a single 22 L back gas is single backmount', () async {
      await expectClassified('a', const [
        _Tank('backGas', volume: 22),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('a D12 name is single backmount', () async {
      await expectClassified('a', const [
        _Tank('backGas', name: 'D12'),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('a twin preset name is single backmount', () async {
      await expectClassified('a', const [
        _Tank('backGas', preset: 'twin_12'),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('single backmount', () async {
      await expectClassified('a', const [
        _Tank('backGas', volume: 12),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('other, with only a stage', () async {
      await expectClassified(
        'a',
        const [_Tank('stage')],
        base: TankBaseConfiguration.other,
        extras: const {TankConfigurationExtra.stages},
      );
    });

    test('no tanks', () async {
      await expectClassified(
        'a',
        const [],
        base: TankBaseConfiguration.noTanks,
      );
    });
  });

  group('extras', () {
    test('stages and deco gas', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12),
          _Tank('stage'),
          _Tank('deco', o2: 50),
        ],
        base: TankBaseConfiguration.singleBackmount,
        extras: const {
          TankConfigurationExtra.stages,
          TankConfigurationExtra.decoGas,
          TankConfigurationExtra.multiGas,
        },
      );
    });

    test('multi-gas by a pressure drop on a recorded dive', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12),
          _Tank('deco', o2: 50, start: 200, end: 150),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {
          TankConfigurationExtra.decoGas,
          TankConfigurationExtra.multiGas,
        },
      );
    });

    test('multi-gas by a gas switch', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12),
          _Tank('backGas', volume: 12, o2: 32),
        ],
        profile: true,
        switches: const [(1, 600)],
        base: TankBaseConfiguration.singleBackmount,
        extras: const {TankConfigurationExtra.multiGas},
      );
    });

    test('a hand-logged dive breathed every gas it lists', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12),
          _Tank('backGas', volume: 12, o2: 32),
        ],
        base: TankBaseConfiguration.singleBackmount,
        extras: const {TankConfigurationExtra.multiGas},
      );
    });

    test('multi-gas by helium alone', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12),
          _Tank('backGas', volume: 12, he: 30),
        ],
        base: TankBaseConfiguration.singleBackmount,
        extras: const {TankConfigurationExtra.multiGas},
      );
    });

    test(
      'a recorded dive with an unused second gas is not multi-gas',
      () async {
        await expectClassified(
          'a',
          const [
            _Tank('backGas', volume: 12),
            _Tank('backGas', volume: 12, o2: 32),
          ],
          profile: true,
          base: TankBaseConfiguration.singleBackmount,
        );
      },
    );
  });

  // Issue #5730: a stage the diver added by hand to a downloaded dive, with
  // no pressures and no switch, was carried to be breathed.
  group('a cylinder added by hand to a downloaded dive', () {
    test('counts as breathed beside a computer\'s cylinder', () async {
      await insertComputer('perdix');
      await expectClassified(
        'a',
        const [
          _Tank(
            'backGas',
            o2: 25,
            volume: 15,
            start: 223,
            end: 86,
            computerId: 'perdix',
            sourceTankIndex: 0,
          ),
          _Tank('stage', o2: 46, volume: 10),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {
          TankConfigurationExtra.stages,
          TankConfigurationExtra.multiGas,
        },
      );
    });

    test('counts beside a cylinder stamped only by its source index', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12, start: 200, end: 90, sourceTankIndex: 0),
          _Tank('deco', o2: 50, volume: 7),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {
          TankConfigurationExtra.decoGas,
          TankConfigurationExtra.multiGas,
        },
      );
    });

    test('a computer row a series exchange left at -1 is not added by '
        'hand', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12, start: 200, end: 90, sourceTankIndex: 0),
          _Tank('deco', o2: 50, volume: 7, sourceTankIndex: kNoSourceTankIndex),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {TankConfigurationExtra.decoGas},
      );
    });

    test('an unstamped row listed before the stamped ones is not added by '
        'hand', () async {
      await expectClassified(
        'a',
        const [
          _Tank('backGas', volume: 12, start: 200, end: 90),
          _Tank('deco', o2: 50, volume: 7),
          _Tank('stage', volume: 7, sourceTankIndex: 2),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {
          TankConfigurationExtra.stages,
          TankConfigurationExtra.decoGas,
        },
      );
    });

    test('does not count when its pressure did not change', () async {
      await insertComputer('perdix');
      await expectClassified(
        'a',
        const [
          _Tank(
            'backGas',
            volume: 12,
            start: 200,
            end: 90,
            computerId: 'perdix',
          ),
          _Tank('stage', o2: 50, volume: 7, start: 200, end: 200),
        ],
        profile: true,
        base: TankBaseConfiguration.singleBackmount,
        extras: const {TankConfigurationExtra.stages},
      );
    });
  });

  group('stored values this build cannot read', () {
    test('an unknown role reads as back gas', () async {
      await expectClassified('a', const [
        _Tank('hoverTank', volume: 12),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('an unknown mode reads as open circuit', () async {
      await expectClassified(
        'a',
        const [_Tank('backGas', volume: 12)],
        mode: 'gillBreathing',
        base: TankBaseConfiguration.singleBackmount,
      );
    });

    test('a NULL mode reads as open circuit', () async {
      final row = await db
          .customSelect(
            "SELECT $kTankConfigBaseFunction(NULL, 0, NULL, NULL, '[]', '[]', 0) "
            'AS base',
          )
          .getSingle();
      expect(row.read<String>('base'), 'noTanks');
    });

    test('corrupt shared_computer_ids does not throw', () async {
      await expectClassified('a', const [
        _Tank('backGas', volume: 12, shared: 'not json'),
      ], base: TankBaseConfiguration.singleBackmount);
    });

    test('a stored value of the wrong type does not fail the query', () async {
      await insertDive('a');
      await insertProfile('a');
      await insertTank('a-0', 'a', 0, const _Tank('backGas'));
      await insertTank('a-1', 'a', 1, const _Tank('backGas', o2: 32));
      await insertSwitch('a', 'a-1', 600);
      await db.customStatement(
        "UPDATE dive_tanks SET volume = '12 L' WHERE id = 'a-0'",
      );
      await db.customStatement('UPDATE gas_switches SET timestamp = 600.5');

      final result = await viaSql('a');
      expect(result.base, TankBaseConfiguration.singleBackmount);
      expect(result.extras, {TankConfigurationExtra.multiGas});
    });

    test('tank names needing JSON escaping still classify', () async {
      // The name no longer decides the base (issue #3374); it still has to
      // survive the JSON round trip without failing the query.
      await expectClassified('a', const [
        _Tank('twinSet', name: 'Doppel "12"'),
      ], base: TankBaseConfiguration.twinBackmount);
      await expectClassified('b', const [
        _Tank('backGas', name: r'Tauchgerät\2x12'),
      ], base: TankBaseConfiguration.singleBackmount);
    });
  });

  group('consolidated dives', () {
    setUp(() async {
      await insertComputer('primary');
      await insertComputer('other');
    });

    test('only the primary recording\'s cylinders count', () async {
      await insertDive('a');
      await insertSource('s', 'a', 'primary');
      await insertTank(
        'a-0',
        'a',
        0,
        const _Tank('backGas', volume: 12, computerId: 'primary'),
      );
      await insertTank(
        'a-1',
        'a',
        1,
        const _Tank('backGas', volume: 12, computerId: 'other'),
      );

      final result = await viaSql('a');
      expect(result.base, TankBaseConfiguration.singleBackmount);
    });

    test('another computer\'s cylinder on a transmitter of its own counts '
        '(#5810)', () async {
      // A stage on the primary's gas: a copy by gas alone, but a second
      // transmitter makes it a second cylinder.
      await insertDive('a');
      await insertSource('s', 'a', 'primary');
      await insertTank(
        'a-0',
        'a',
        0,
        const _Tank(
          'backGas',
          volume: 12,
          o2: 32,
          computerId: 'primary',
          serial: '1',
        ),
      );
      await insertTank(
        'a-1',
        'a',
        1,
        const _Tank(
          'stage',
          volume: 7,
          o2: 32,
          computerId: 'other',
          serial: '2',
        ),
      );

      final result = await viaSql('a');
      expect(result.extras, contains(TankConfigurationExtra.stages));
    });

    test('a cylinder naming no computer belongs to its source', () async {
      await insertDive('a');
      await insertSource('s', 'a', 'primary');
      await insertSource('another', 'a', 'other', primary: false);
      await insertTank(
        'a-0',
        'a',
        0,
        const _Tank('backGas', volume: 12, sourceId: 's'),
      );
      await insertTank(
        'a-1',
        'a',
        1,
        const _Tank('backGas', volume: 12, sourceId: 'another'),
      );

      final result = await viaSql('a');
      expect(result.base, TankBaseConfiguration.singleBackmount);
    });

    test('a primary owning none keeps every cylinder', () async {
      await insertDive('a');
      await insertSource('s', 'a', 'primary');
      await insertTank(
        'a-0',
        'a',
        0,
        const _Tank('sidemountLeft', computerId: 'other'),
      );

      final result = await viaSql('a');
      expect(result.base, TankBaseConfiguration.sidemount);
    });

    test(
      'a gas switch on another computer\'s copy of a cylinder is ignored',
      () async {
        // A backup left on air beside a primary on 32%: its back gas is the
        // same cylinder on a stale mix, not a second gas.
        await insertDive('a');
        await insertSource('s', 'a', 'primary');
        await insertProfile('a');
        await insertTank(
          'a-0',
          'a',
          0,
          const _Tank('backGas', volume: 12, o2: 32, computerId: 'primary'),
        );
        await insertTank(
          'a-1',
          'a',
          1,
          const _Tank('backGas', volume: 12, computerId: 'other'),
        );
        await insertSwitch('a', 'a-1', 600);

        final result = await viaSql('a');
        expect(result.extras, isEmpty);
      },
    );

    test('a stage only another computer logged counts (issue #4420)', () async {
      await insertDive('a');
      await insertSource('s', 'a', 'primary');
      await insertProfile('a');
      await insertTank(
        'a-0',
        'a',
        0,
        const _Tank(
          'sidemountLeft',
          volume: 10,
          start: 196,
          end: 153,
          computerId: 'primary',
        ),
      );
      await insertTank(
        'a-1',
        'a',
        1,
        const _Tank(
          'sidemountRight',
          volume: 10,
          start: 197,
          end: 138,
          computerId: 'primary',
        ),
      );
      await insertTank(
        'a-2',
        'a',
        2,
        const _Tank(
          'stage',
          volume: 10,
          o2: 46,
          start: 170,
          end: 170,
          computerId: 'other',
        ),
      );

      final result = await viaSql('a');
      expect(result.base, TankBaseConfiguration.sidemount);
      expect(result.extras, {TankConfigurationExtra.stages});
    });

    test(
      'a deco gas only another computer logged counts with its switch',
      () async {
        await insertDive('a');
        await insertSource('s', 'a', 'primary');
        await insertProfile('a');
        await insertTank(
          'a-0',
          'a',
          0,
          const _Tank('backGas', volume: 12, computerId: 'primary'),
        );
        await insertTank(
          'a-1',
          'a',
          1,
          const _Tank('deco', volume: 7, o2: 50, computerId: 'other'),
        );
        await insertSwitch('a', 'a-1', 600);

        final result = await viaSql('a');
        expect(result.extras, {
          TankConfigurationExtra.decoGas,
          TankConfigurationExtra.multiGas,
        });
      },
    );
  });

  test(
    'tanks are read in tank_order, whatever order they were stored',
    () async {
      await insertDive('a');
      await insertProfile('a');
      // The second cylinder goes in first. Read in storage order it would be
      // the starting gas, and a switch to it would leave one gas breathed.
      await insertTank(
        'a-1',
        'a',
        1,
        const _Tank('backGas', o2: 32, volume: 12),
      );
      await insertTank('a-0', 'a', 0, const _Tank('backGas', volume: 12));
      await insertSwitch('a', 'a-1', 600);

      final result = await viaSql('a');
      expect(result.extras, {TankConfigurationExtra.multiGas});
    },
  );

  group('decodeTankConfigSummary', () {
    test('a base with no extras', () {
      final result = decodeTankConfigSummary('sidemount,');
      expect(result.base, TankBaseConfiguration.sidemount);
      expect(result.extras, isEmpty);
    });

    test('a base with several extras', () {
      final result = decodeTankConfigSummary('noTanks,stages,multiGas,');
      expect(result.base, TankBaseConfiguration.noTanks);
      expect(result.extras, {
        TankConfigurationExtra.stages,
        TankConfigurationExtra.multiGas,
      });
    });
  });
}
