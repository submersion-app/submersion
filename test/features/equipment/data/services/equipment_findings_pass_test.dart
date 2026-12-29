import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/equipment/data/repositories/dive_sensor_summary_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_findings_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/data/services/equipment_condition_refresher.dart';
import 'package:submersion/features/equipment/data/services/equipment_findings_pass.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_thresholds.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';

import '../../../../helpers/test_database.dart';

/// Refreshes every item but [failing], which throws.
class _Refresher extends EquipmentConditionRefresher {
  final String failing;
  final visited = <String>[];

  _Refresher(this.failing)
    : super(
        equipment: EquipmentRepository(),
        observations: EquipmentObservationRepository(),
        incidents: IncidentRepository(),
        transmitters: TransmitterRepository(),
        summaries: DiveSensorSummaryRepository(),
        findings: EquipmentFindingsRepository(),
      );

  @override
  Future<List<EquipmentFinding>> ensureCurrentItem(
    EquipmentItem item, {
    required ExposureThresholds thresholds,
    required bool engineEnabled,
    DateTime? now,
  }) async {
    visited.add(item.id);
    if (item.id == failing) throw StateError('bad evidence');
    return const [];
  }
}

void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test(
    'an item whose refresh throws is counted and the pass goes on',
    () async {
      // One item's bad evidence must not abort the pass over the rest.
      final refresher = _Refresher('bad');
      final result = await EquipmentFindingsPass(refresher: refresher).run(
        items: const [
          EquipmentItem(id: 'bad', name: 'Bad', type: EquipmentType.regulator),
          EquipmentItem(id: 'good', name: 'Good', type: EquipmentType.bcd),
        ],
        thresholds: ExposureThresholds.defaults,
      );
      expect(refresher.visited, ['bad', 'good']);
      expect(result.items, 2);
      expect(result.failed, 1);
      expect(result.cancelled, isFalse);
    },
  );

  test('a pass leaves rental gear out (issue #5838)', () async {
    // Not the diver's to maintain, so no rule is run over it.
    for (final (id, status) in [('mine', 'active'), ('hire', 'rental')]) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'regulator',
              createdAt: 1,
              updatedAt: 1,
              status: Value(status),
            ),
          );
    }
    final pass = EquipmentFindingsPass(refresher: _Refresher('none'));

    expect((await pass.activeItems()).map((i) => i.id), ['mine']);
    expect((await pass.itemsById(['mine', 'hire'])).map((i) => i.id), ['mine']);
  });

  test('a pass leaves fill cards out (issue #6093)', () async {
    for (final (id, type) in [('reg', 'regulator'), ('card', 'fillCard')]) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: type,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    final pass = EquipmentFindingsPass(refresher: _Refresher('none'));

    expect((await pass.activeItems()).map((i) => i.id), ['reg']);
    expect((await pass.itemsById(['reg', 'card'])).map((i) => i.id), ['reg']);
  });

  test('itemsById includes an item shared with the diver', () async {
    // Issue #2046: a shared item is as much the sharee's as an owned one.
    for (final id in ['owner', 'wife']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'reg',
            name: 'Reg',
            type: 'regulator',
            createdAt: 1,
            updatedAt: 1,
            diverId: const Value('owner'),
          ),
        );
    final pass = EquipmentFindingsPass(refresher: _Refresher('none'));
    expect(await pass.itemsById(['reg'], diverId: 'wife'), isEmpty);
    await EquipmentShareRepository().shareMany(
      equipmentIds: ['reg'],
      diverIds: ['wife'],
      actingDiverId: 'owner',
    );
    final items = await pass.itemsById(['reg'], diverId: 'wife');
    expect(items.map((i) => i.id), ['reg']);
  });

  test('the pass reads the active diver\'s settings', () async {
    // No active diver: the defaults the app would show.
    final defaults = await EquipmentFindingsPass.loadActiveDiverInputs();
    expect(defaults.diverId, isNull);
    expect(defaults.engineEnabled, isTrue);
    expect(defaults.thresholds, ExposureThresholds.defaults);

    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'me',
            name: 'Me',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await DiverRepository().setActiveDiverIdInSettings('me');
    await DiverSettingsRepository().createSettingsForDiver(
      'me',
      settings: const AppSettings(
        conditionEngineEnabled: false,
        coldWaterThresholdC: 12,
      ),
    );
    final inputs = await EquipmentFindingsPass.loadActiveDiverInputs();
    expect(inputs.diverId, 'me');
    expect(inputs.engineEnabled, isFalse);
    expect(inputs.thresholds.coldWaterC, 12);
  });
}
