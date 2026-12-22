import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide CylinderConfigItem;
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/test_database.dart';

/// Placing a transmitter on a configuration's cylinder sets it up (issue
/// #5323), so the unknown-transmitter finding on its dives has to follow
/// each change to the configurations that name it, or it outlives the
/// setup it reported missing.
void main() {
  late AppDatabase db;
  late CylinderConfigRepository configs;
  final now = DateTime.utc(2026, 12, 1);

  setUp(() async {
    db = await setUpTestDatabase();
    QualityScanScheduler.enabled = true;
    addTearDown(applyGlobalTestDefaults);
    configs = CylinderConfigRepository();

    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver-1',
            name: 'Alex',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'tx',
            name: 'Tx',
            type: 'transmitter',
            createdAt: 1,
            updatedAt: 1,
            diverId: const Value('diver-1'),
          ),
        );
    final entry = DateTime.utc(2026, 7, 1, 10);
    await DiveRepository().createDive(
      domain.Dive(
        id: 'd1',
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 40),
        maxDepth: 30,
        diverId: 'diver-1',
        tanks: const [
          domain.DiveTank(
            id: 't1',
            gasMix: domain.GasMix(o2: 21, he: 0),
            transmitterSerial: '555',
          ),
        ],
      ),
    );
    // A key with no cylinder of its own: not set up, so its dives nudge.
    await TransmitterRepository().create(
      Transmitter(
        id: 'e1',
        diverId: 'diver-1',
        transmitterSerial: '555',
        label: 'Main',
        transmitterEquipmentId: 'tx',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await QualityScanScheduler.instance.idle;
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> openDetectors() async => {
    for (final f in await QualityFindingsRepository().getFindings(
      diveId: 'd1',
      status: QualityStatus.open,
    ))
      f.detectorId,
  };

  CylinderConfigItem cylinder(String configId, {String? transmitter}) =>
      CylinderConfigItem(
        id: '',
        configId: configId,
        tankRole: TankRole.twinSet,
        transmitterEquipmentId: transmitter,
        createdAt: now,
        updatedAt: now,
      );

  test('placing the transmitter retires the unknown-transmitter finding, '
      'and taking it off brings it back', () async {
    expect(await openDetectors(), contains('unknown_transmitter'));

    final id = await configs.createConfig(diverId: 'diver-1', name: 'Doubles');
    await configs.saveItems(id, [cylinder(id, transmitter: 'tx')]);
    await QualityScanScheduler.instance.idle;
    expect(await openDetectors(), isNot(contains('unknown_transmitter')));

    final placed = (await configs.getConfigById(id))!.items.single;
    await configs.saveItems(id, [
      placed.copyWith(clearTransmitterEquipmentId: true),
    ]);
    await QualityScanScheduler.instance.idle;
    expect(await openDetectors(), contains('unknown_transmitter'));
  });

  test('deleting the configuration brings the finding back', () async {
    final id = await configs.createConfig(diverId: 'diver-1', name: 'Doubles');
    await configs.saveItems(id, [cylinder(id, transmitter: 'tx')]);
    await QualityScanScheduler.instance.idle;
    expect(await openDetectors(), isNot(contains('unknown_transmitter')));

    await configs.deleteConfig(id);
    await QualityScanScheduler.instance.idle;
    expect(await openDetectors(), contains('unknown_transmitter'));
  });
}
