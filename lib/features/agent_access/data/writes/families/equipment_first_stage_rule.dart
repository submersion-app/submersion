import 'package:submersion/core/constants/enums.dart' show EquipmentType;
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/object_list_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

/// A block for a connection, port or rating written on a regulator that has
/// a first stage part, or null (issue #5807). The app shows, filters and
/// matches such a regulator by its first stage, so the value would be
/// written where nothing reads it.
///
/// A value the regulator stores already may be repeated, since attributes
/// are written as the whole list, and leaving one out clears it. [type] is
/// the type the item will have.
Future<PlanBlock?> firstStageSpecProblem(
  WriteCheck check,
  RecordRepositories repositories,
  EquipmentType type,
) async {
  final id = check.id;
  final attributes = check.values['attributes'];
  if (id == null || attributes == null || type != EquipmentType.regulator) {
    return null;
  }
  final specs = [
    for (final item in ObjectListCodec.items(attributes))
      if (item['is_custom'] != true &&
          kFirstStageSpecKeys.contains(item['key']))
        item,
  ];
  if (specs.isEmpty) return null;
  final stored = await repositories.equipment.getEquipmentById(id);
  for (final spec in specs) {
    final key = spec['key']! as String;
    final own = stored?.attr(key);
    if (own != null &&
        own.valueText == spec['value_text'] &&
        own.valueNum == (spec['value_num'] as num?)?.toDouble()) {
      continue;
    }
    final stage = await _firstStageSoFar(check, repositories, id);
    return stage == null
        ? null
        : PlanBlock(
            BlockReason.invalidValue,
            'attributes: $key belongs to this regulator\'s first stage; write '
            'it on ${stage.name} (${stage.id}).',
          );
  }
  return null;
}

/// The first of regulator [id]'s first stages once the changes before this
/// one in the set have run: parts removed or swapped, items deleted or
/// retyped, and parts added.
Future<EquipmentItem?> _firstStageSoFar(
  WriteCheck check,
  RecordRepositories repositories,
  String id,
) async {
  const parts = 'equipment_components';
  final soFar = check.soFar;
  final removed = soFar.deleted[parts] ?? const {};
  final gone = soFar.deleted['equipment'] ?? const {};
  final partIds = [
    for (final part in await repositories.equipmentComponents.getComponents(id))
      if (!removed.contains(part.id))
        soFar.values[(parts, part.id)]?['component_equipment_id'] as String? ??
            part.componentEquipmentId,
    for (final added in soFar.created[parts] ?? const <Map<String, Object?>>[])
      if (added['parent_equipment_id'] == id)
        added['component_equipment_id']! as String,
  ];
  for (final partId in partIds) {
    if (gone.contains(partId)) continue;
    final item = await repositories.equipment.getEquipmentById(partId);
    final type =
        soFar.values[('equipment', partId)]?['type'] ?? item?.type.name;
    if (item != null && type == EquipmentType.firstStage.name) return item;
  }
  return null;
}
