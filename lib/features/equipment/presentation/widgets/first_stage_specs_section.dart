import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_block.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_notice.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';

/// A regulator set's first-stage part of the Details card, the same locked
/// and in the editor (issue #5807): the notice while [set] still stores
/// such values itself, then a block for each of [stages], in part order.
/// Takes no room when there is no first stage.
class FirstStageSpecsSection extends StatelessWidget {
  const FirstStageSpecsSection({
    super.key,
    required this.set,
    required this.stages,
    required this.units,
    required this.onMove,
  });

  final EquipmentItem set;
  final List<EquipmentItem> stages;
  final UnitFormatter units;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) => DetailRowGroup(
    // One label column for every block, so a twinset's values line up.
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stages.isNotEmpty && firstStageSpecsOf(set).isNotEmpty)
          FirstStageSpecsNotice(set: set, units: units, onMove: onMove),
        for (final stage in stages)
          FirstStageSpecsBlock(stage: stage, units: units),
      ],
    ),
  );
}
