import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_spec_move.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which first stages [set]'s own first-stage values move to, and with
/// which values where the two differ (issue #5807). Writes nothing.
///
/// With one first stage and nothing that differs there is nothing to ask,
/// and it answers at once. Null when the diver dismissed the question.
Future<List<FirstStageMoveTarget>?> chooseFirstStageMove(
  BuildContext context, {
  required EquipmentItem set,
  required List<EquipmentItem> stages,
}) async {
  if (stages.isEmpty) return null;
  if (stages.length == 1 &&
      firstStageSpecConflicts(set, stages.single).isEmpty) {
    return [(stage: stages.single, takeFromSet: const <String>{})];
  }
  return showModalBottomSheet<List<FirstStageMoveTarget>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _MoveSheet(set: set, stages: stages),
  );
}

class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({required this.set, required this.stages});

  final EquipmentItem set;
  final List<EquipmentItem> stages;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  late Set<String> _ticked = {for (final stage in widget.stages) stage.id};

  /// The fields each first stage takes from the set, by its id. Its own
  /// value starts chosen.
  Map<String, Set<String>> _fromSet = const {};

  bool get _several => widget.stages.length > 1;

  void _tick(String stageId, bool on) => setState(() {
    _ticked = on
        ? {..._ticked, stageId}
        : {
            for (final id in _ticked)
              if (id != stageId) id,
          };
  });

  void _choose(String stageId, String key, bool fromSet) => setState(() {
    final chosen = _fromSet[stageId] ?? const <String>{};
    _fromSet = {
      ..._fromSet,
      stageId: fromSet ? {...chosen, key} : chosen.difference({key}),
    };
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s24,
        0,
        Spacing.s24,
        Spacing.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.equipment_firstStage_moveTitle,
            style: theme.textTheme.titleMedium,
          ),
          if (_several) ...[
            const SizedBox(height: Spacing.s4),
            Text(
              l10n.equipment_firstStage_whichStages,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: Spacing.s12),
          for (final stage in widget.stages) ...[
            if (_several)
              CheckboxListTile(
                key: ValueKey('first-stage-tick-${stage.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _ticked.contains(stage.id),
                onChanged: (on) => _tick(stage.id, on ?? false),
                title: Text(stage.name),
              )
            else
              Text(stage.name, style: theme.textTheme.titleSmall),
            if (_ticked.contains(stage.id))
              for (final key in firstStageSpecConflicts(widget.set, stage))
                _choice(context, stage, key),
          ],
          const SizedBox(height: Spacing.s16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Spacing.s8,
            runSpacing: Spacing.s8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.common_action_cancel),
              ),
              FilledButton(
                key: const ValueKey('first-stage-move-confirm'),
                onPressed: _ticked.isEmpty
                    ? null
                    : () => Navigator.of(context).pop([
                        for (final stage in widget.stages)
                          if (_ticked.contains(stage.id))
                            (
                              stage: stage,
                              takeFromSet: _fromSet[stage.id] ?? const {},
                            ),
                      ]),
                child: Text(l10n.equipment_firstStage_moveAction),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Which of the two values [stage] is to have for [key].
  Widget _choice(BuildContext context, EquipmentItem stage, String key) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    String valueOf(EquipmentItem item) => formatAttributeValue(
      item.attr(key)!,
      EquipmentAttributeCatalog.defFor(key),
      units,
      l10n,
    );
    return Padding(
      // Under several ticks, set in so it reads as its own stage's.
      padding: EdgeInsetsDirectional.only(
        start: _several ? Spacing.s24 : 0,
        top: Spacing.s8,
      ),
      child: RadioGroup<bool>(
        groupValue: _fromSet[stage.id]?.contains(key) ?? false,
        onChanged: (fromSet) => _choose(stage.id, key, fromSet ?? false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              attributeLabel(l10n, key),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            RadioListTile<bool>(
              key: ValueKey('first-stage-keep-${stage.id}-$key'),
              contentPadding: EdgeInsets.zero,
              value: false,
              title: Text(l10n.equipment_firstStage_onStage(valueOf(stage))),
            ),
            RadioListTile<bool>(
              key: ValueKey('first-stage-take-${stage.id}-$key'),
              contentPadding: EdgeInsets.zero,
              value: true,
              title: Text(l10n.equipment_firstStage_onSet(valueOf(widget.set))),
            ),
          ],
        ),
      ),
    );
  }
}
