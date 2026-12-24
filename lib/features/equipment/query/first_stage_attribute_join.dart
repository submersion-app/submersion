import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

/// The first stages [item] (an equipment alias or token) is assembled from,
/// as `firstStagesOf` picks them: its direct parts of that type, for a
/// regulator only.
String _firstStageIds(String item) =>
    'SELECT ec.component_equipment_id FROM equipment_components ec '
    'JOIN equipment fs ON fs.id = ec.component_equipment_id '
    'WHERE ec.parent_equipment_id = $item.id '
    "AND fs.type = '${EquipmentType.firstStage.name}' "
    "AND $item.type = '${EquipmentType.regulator.name}'";

final String _specKeyList = [
  for (final key in kFirstStageSpecKeys) "'$key'",
].join(', ');

/// Which attribute rows an item has, for the query engine: its own, except
/// that a regulator set's first-stage values are its first stages' rows and
/// never a copy of its own (issue #5807). The SQL form of
/// `withFirstStageSpecsOf`, for every first stage the set has.
///
/// A row counts when exactly one of these holds: it is the item's own, or
/// it is a value that belongs to the item's first stage.
final String equipmentAttributeJoinSql =
    '({to}.equipment_id IN (SELECT {from}.id UNION ALL '
    '${_firstStageIds('{from}')}) '
    'AND ({to}.equipment_id = {from}.id) <> '
    '({to}.is_custom = 0 AND {to}.attr_key IN ($_specKeyList) '
    'AND EXISTS (${_firstStageIds('{from}')})))';
