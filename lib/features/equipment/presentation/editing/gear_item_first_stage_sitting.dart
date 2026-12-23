import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_spec_move.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_sitting_refusal.dart';

const String _repositoryKey = 'equipment.firstStageSpecs.repo';
const String _changesKey = 'equipment.firstStageSpecs';

/// The first-stage values a sitting changes, by first stage id and then by
/// field; a null value clears the field.
typedef _FirstStageChanges = Map<String, Map<String, EquipmentAttribute?>>;

_FirstStageChanges _changes(EditSession<EquipmentItem> session) =>
    session.recall<_FirstStageChanges>(_changesKey) ?? const {};

/// A regulator set and where its own first-stage values move to: the first
/// stage as shown, and the fields it takes from the set though it has a
/// value of its own.
typedef FirstStageMoveTarget = ({EquipmentItem stage, Set<String> takeFromSet});

/// Keeps the repository the held write uses, read as the sitting starts: it
/// outlives the page.
void holdFirstStageWriter(
  EditSession<EquipmentItem> session,
  ProviderRead read,
) => session.remember(_repositoryKey, read(equipmentRepositoryProvider));

/// Holds the first-stage fields on which [next] differs from [shown], a
/// first stage of the sitting's regulator set, to be written with the
/// sitting's Save (issue #5807). Fields held before stay held. Nothing else
/// about the first stage is written.
void holdFirstStageSpecs(
  EditSession<EquipmentItem> session, {
  required EquipmentItem shown,
  required EquipmentItem next,
}) {
  if (session.isFrozen || session.isDisposed) return;
  final changed = {
    for (final key in kFirstStageSpecKeys)
      if (catalogueComparableValue(shown.attr(key)) !=
          catalogueComparableValue(next.attr(key)))
        key: next.attr(key),
  };
  if (changed.isEmpty) return;
  final held = _changes(session);
  session
    ..remember(_changesKey, <String, Map<String, EquipmentAttribute?>>{
      ...held,
      shown.id: {...?held[shown.id], ...changed},
    })
    ..holdChange(
      _changesKey,
      cardId: GearItemCardId.details.name,
      write: () => _writeFirstStages(session),
    );
}

/// [stage] with what the sitting holds for it, as the page shows it.
EquipmentItem firstStageInSitting(
  EditSession<EquipmentItem> session,
  EquipmentItem stage,
) => _withChanges(stage, _changes(session)[stage.id] ?? const {});

EquipmentItem _withChanges(
  EquipmentItem stage,
  Map<String, EquipmentAttribute?> changes,
) => changes.isEmpty
    ? stage
    : stage.copyWith(
        attributes: [
          for (final a in stage.attributes)
            if (a.isCustom || !changes.containsKey(a.key)) a,
          ...changes.values.nonNulls,
        ],
      );

/// Holds the move of the set's own first-stage values to each of [targets],
/// and takes them off the set. Cancel puts everything back.
void holdFirstStageMove(
  EditSession<EquipmentItem> session,
  List<FirstStageMoveTarget> targets,
) {
  if (targets.isEmpty || session.isFrozen || session.isDisposed) return;
  final set = session.working;
  for (final (:stage, :takeFromSet) in targets) {
    holdFirstStageSpecs(
      session,
      shown: stage,
      next: stageAfterMove(set, stage, takeFromSet: takeFromSet),
    );
  }
  for (final own in firstStageSpecsOf(set)) {
    session.set(gearAttributeField(own.key), null);
  }
}

/// Writes the held fields onto each first stage as stored now, so anything
/// else changed on it meanwhile is kept. Refuses the whole Save when one no
/// longer exists: the set would have given its values up for nothing.
Future<void> _writeFirstStages(EditSession<EquipmentItem> session) async {
  final repository =
      session.recall<EquipmentRepository>(_repositoryKey) ??
      EquipmentRepository();
  for (final MapEntry(key: id, value: changes) in _changes(session).entries) {
    final stored = await repository.getEquipmentById(id);
    if (stored == null) {
      throw RecordSittingRefusal((l) => l.equipment_firstStage_gone);
    }
    await repository.updateEquipment(
      _withChanges(stored, changes),
      notify: false,
    );
  }
}
