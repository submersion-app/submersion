import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_ascent_stages_editor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The "Ascent setpoint switches" entry of the decompression settings (issue
/// #5923): the diver's default CCR ascent setpoint stages, opening
/// [CcrAscentStagesDialog] to edit them.
class CcrAscentStagesTile extends ConsumerWidget {
  const CcrAscentStagesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final stages = ref.watch(ccrAscentSetpointStagesProvider);
    final units = ref.watch(unitFormatterProvider);

    return ListTile(
      leading: const Icon(Icons.stairs_outlined),
      title: Text(l10n.ccrAscentStages_title),
      subtitle: Text(formatAscentStages(l10n, units, stages)),
      trailing: const Icon(Icons.edit),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => CcrAscentStagesDialog(
          initialStages: stages,
          units: units,
          onSave: ref
              .read(settingsProvider.notifier)
              .setCcrAscentSetpointStages,
        ),
      ),
    );
  }
}

/// Edits the diver's default CCR ascent setpoint stages: a setpoint and the
/// depth it applies from per row, sorted deepest first on save.
class CcrAscentStagesDialog extends StatefulWidget {
  const CcrAscentStagesDialog({
    super.key,
    required this.initialStages,
    required this.units,
    required this.onSave,
  });

  final List<SetpointStage> initialStages;
  final UnitFormatter units;
  final ValueChanged<List<SetpointStage>> onSave;

  @override
  State<CcrAscentStagesDialog> createState() => _CcrAscentStagesDialogState();
}

class _CcrAscentStagesDialogState extends State<CcrAscentStagesDialog> {
  late List<SetpointStage> _stages = widget.initialStages;
  final _editor = GlobalKey<CcrAscentStagesEditorState>();

  /// Wide enough for a stage's two fields side by side on a desktop.
  static const double _contentWidth = 560;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: Text(l10n.ccrAscentStages_title),
      content: SizedBox(
        width: _contentWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.ccrAscentStages_info, style: textTheme.bodySmall),
              const SizedBox(height: Spacing.s12),
              CcrAscentStagesEditor(
                key: _editor,
                stages: _stages,
                units: widget.units,
                onChanged: (stages) => setState(() => _stages = stages),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.settings_decompression_dialog_cancel),
        ),
        FilledButton(
          onPressed: () {
            // Settle a value still being typed: commit() reports it through
            // onChanged, whose setState updates _stages synchronously.
            _editor.currentState?.commit();
            widget.onSave(_stages);
            Navigator.of(context).pop();
          },
          child: Text(l10n.settings_decompression_dialog_save),
        ),
      ],
    );
  }
}
