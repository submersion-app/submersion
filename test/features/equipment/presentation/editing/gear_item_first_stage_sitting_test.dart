import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/equipment/data/services/gear_item_edit_save_service.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_components_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_sitting_refusal.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import '../../../../helpers/test_database.dart';

/// A repository whose items cannot be read.
class _UnreadableEquipment extends EquipmentRepository {
  @override
  Future<List<EquipmentItem>> getEquipmentByIds(List<String> ids) async =>
      throw StateError('unreadable');
}

/// A regulator set's sitting holds changes to its first stage and writes
/// them with its own Save (issue #5807).
void main() {
  late AppDatabase db;
  late EquipmentRepository equipment;
  late EditSession<EquipmentItem> session;
  final changeLog = ChangeLogRepository();

  Future<EquipmentItem> stored(String id) async =>
      (await equipment.getEquipmentById(id))!;

  T read<T>(ProviderListenable<T> provider) =>
      (identical(provider, equipmentRepositoryProvider)
              ? equipment
              : throw ArgumentError('$provider'))
          as T;

  Future<void> save() =>
      GearItemEditSaveService(equipment, GearPhotoRepository()).save(
        equipmentId: session.stored.id,
        apply: (s) => gearItemToSave(s, session.applyTo(s)),
        changedCardIds: session.changedCardIds,
        alsoWrite: session.hasHeldWrites ? session.runHeldWrites : null,
        alsoWriteIsAChange: session.hasHeldChanges,
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    equipment = EquipmentRepository();
    for (final item in [
      gearWith(
        'set',
        EquipmentType.regulator,
        attrs: {
          'connection': 'din',
          'din_thread': 'm26x2',
          'lp_ports': 5,
          'dry_weight_kg': 1.2,
        },
      ),
      gearWith('other', EquipmentType.regulator),
      gearWith(
        'dst',
        EquipmentType.firstStage,
        brand: 'Apeks',
        attrs: {'lp_ports': 4},
      ),
      gearWith('mk25', EquipmentType.firstStage),
    ]) {
      await equipment.createEquipment(item);
    }
    final parts = EquipmentComponentRepository();
    await parts.addComponent(parentId: 'set', componentId: 'dst');
    await parts.addComponent(parentId: 'other', componentId: 'dst');
    session = EditSession(await stored('set'));
    addTearDown(session.dispose);
    holdFirstStageWriter(session, read);
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
  });
  tearDown(tearDownTestDatabase);

  Future<void> moveTo(
    List<String> ids, {
    Set<String> takeFromSet = const {},
  }) async => holdFirstStageMove(session, [
    for (final id in ids)
      (
        stage: firstStageInSitting(session, await stored(id)),
        takeFromSet: takeFromSet,
      ),
  ]);

  test('a move shows in the sitting at once and changes Details', () async {
    await moveTo(['dst'], takeFromSet: {'lp_ports'});

    expect(session.changedCardIds, {GearItemCardId.details.name});
    expect(curatedValues(session.working), {'dry_weight_kg': 1.2});
    expect(curatedValues(firstStageInSitting(session, await stored('dst'))), {
      'connection': 'din',
      'din_thread': 'm26x2',
      'lp_ports': 5,
    });
    expect(curatedValues(await stored('dst')), {'lp_ports': 4});
  });

  test(
    'Save writes both items as one History entry that reverts as one',
    () async {
      await moveTo(['dst']);
      await save();

      // Its own port count stays, the rest moved; a stage shared with another
      // set reads the same there, since both name the one item.
      expect(curatedValues(await stored('dst')), {
        'connection': 'din',
        'din_thread': 'm26x2',
        'lp_ports': 4,
      });
      expect(curatedValues(await stored('set')), {'dry_weight_kg': 1.2});
      final shared = await EquipmentComponentRepository().getComponents(
        'other',
      );
      expect(curatedValues(shared.single.component!)['connection'], 'din');

      await changeLog.settleAll();
      final ops = await db
          .customSelect('SELECT id FROM change_log_operations')
          .get();
      expect(ops, hasLength(1));
      expect(
        await undoChangeLogOperation(ops.single.read<String>('id')),
        isTrue,
      );
      expect(curatedValues(await stored('dst')), {'lp_ports': 4});
      expect(curatedValues(await stored('set')), {
        'connection': 'din',
        'din_thread': 'm26x2',
        'lp_ports': 5,
        'dry_weight_kg': 1.2,
      });
    },
  );

  test('a move to several stages reaches each', () async {
    await moveTo(['dst', 'mk25']);
    await save();

    expect((await stored('dst')).attrText('connection'), 'din');
    expect((await stored('mk25')).attrText('connection'), 'din');
    expect((await stored('mk25')).attrNum('lp_ports'), 5);
  });

  test('a discarded sitting writes nothing', () async {
    session = EditSession(await stored('set'));
    holdFirstStageWriter(session, read);
    await moveTo(['dst']);
    session.dispose();

    expect(curatedValues(await stored('dst')), {'lp_ports': 4});
    expect((await stored('set')).attrText('connection'), 'din');
  });

  test('what else changed on the stage meanwhile is kept', () async {
    await moveTo(['dst']);
    final now = await stored('dst');
    await equipment.updateEquipment(
      now.copyWith(
        brand: 'Apeks Marine',
        attributes: [
          ...now.attributes,
          EquipmentAttribute.curated(
            equipmentId: 'dst',
            key: 'hp_ports',
            valueNum: 2,
          ),
        ],
      ),
    );
    await save();

    final after = await stored('dst');
    expect(after.brand, 'Apeks Marine');
    expect(after.attrNum('hp_ports'), 2);
    expect(after.attrText('connection'), 'din');
  });

  test('a stage deleted meanwhile refuses the Save, and the set keeps its '
      'values', () async {
    await moveTo(['dst']);
    await equipment.deleteEquipment('dst');

    await expectLater(
      save(),
      throwsA(
        isA<RecordSittingRefusal>().having(
          (r) => r.message(AppLocalizationsEn()),
          'message',
          AppLocalizationsEn().equipment_firstStage_gone,
        ),
      ),
    );
    expect((await stored('set')).attrText('connection'), 'din');
  });

  test(
    'a stage taken off the set later in the sitting is still written',
    () async {
      await moveTo(['dst']);
      final parts = EquipmentComponentRepository();
      final rows = await parts.getComponents('set');
      await parts.removeComponent(rows.single.id);
      await save();

      expect((await stored('dst')).attrText('connection'), 'din');
      expect((await stored('set')).attrText('connection'), isNull);
    },
  );

  test('a second change to a stage adds to the first', () async {
    final stage = await stored('mk25');
    EquipmentItem withValue(EquipmentItem item, String key, double value) =>
        item.copyWith(
          attributes: [
            for (final a in item.attributes)
              if (a.key != key) a,
            EquipmentAttribute.curated(
              equipmentId: item.id,
              key: key,
              valueNum: value,
            ),
          ],
        );
    holdFirstStageSpecs(
      session,
      shown: stage,
      next: withValue(stage, 'lp_ports', 4),
    );
    final shown = firstStageInSitting(session, stage);
    holdFirstStageSpecs(
      session,
      shown: shown,
      next: withValue(shown, 'hp_ports', 2),
    );
    await save();

    expect(curatedValues(await stored('mk25')), {'lp_ports': 4, 'hp_ports': 2});
  });

  test('stages that cannot be read again are the parts\' own copies', () async {
    holdFirstStageSpecs(
      session,
      shown: await stored('dst'),
      next: gearWith('dst', EquipmentType.firstStage, attrs: {'lp_ports': 3}),
    );
    gearItemComponentsList
      ..loadNone(session)
      ..set(session, partsOf('set', [await stored('dst')]));
    equipment = _UnreadableEquipment();

    final stages = await firstStagesInSitting(
      session,
      read,
      as: EquipmentType.regulator,
    );

    expect(stages.map((s) => s.id), ['dst']);
    expect(curatedValues(stages.single), {'lp_ports': 3});
  });

  test('a sitting that held no repository still writes its stages', () async {
    session = EditSession(await stored('set'));
    addTearDown(session.dispose);
    await moveTo(['dst']);
    await save();

    expect((await stored('dst')).attrText('connection'), 'din');
  });

  group('reading the stages again after a Save', () {
    /// Reads again with a stage that answers with [answer].
    Future<int> rereadWith(Future<EquipmentItem?> Function() answer) async {
      await moveTo(['dst']);
      var reads = 0;
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          equipmentItemProvider('dst').overrideWith((ref) {
            reads++;
            return answer();
          }),
        ],
      );
      addTearDown(container.dispose);
      await rereadFirstStages(
        session,
        container,
        timeout: const Duration(milliseconds: 10),
      );
      return reads;
    }

    // The values are written by then, so the Save must not fail for either.
    test('goes on when the read fails', () async {
      expect(await rereadWith(() async => throw StateError('unreadable')), 1);
    });

    test('goes on when the read never answers', () async {
      final never = Completer<EquipmentItem?>();
      expect(await rereadWith(() => never.future), 1);
    });
  });

  test('a change that changes nothing holds nothing', () async {
    final stage = await stored('dst');
    holdFirstStageSpecs(session, shown: stage, next: stage);

    expect(session.hasHeldChanges, isFalse);
  });
}
