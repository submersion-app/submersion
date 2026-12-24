import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/pre_dive/presentation/helpers/checklist_recheck_pause_label.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// Settings > Manage row for how long a strict-order checklist run may sit
/// before the last ticked step must be confirmed (issue #6075).
class ChecklistRecheckTile extends ConsumerWidget {
  const ChecklistRecheckTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListTile(
      key: const ValueKey('settings_manage_checklistRecheck'),
      leading: const Icon(Icons.timer_outlined),
      title: LabelWithControl(
        label: Text(l10n.settings_manage_checklistRecheck),
        // As wide as its longest choice, but never wider than the tile: at a
        // large text size the choice is cut short instead of overflowing.
        control: IntrinsicWidth(
          child: DropdownButton<ChecklistRecheckPause>(
            isExpanded: true,
            value: ref.watch(checklistRecheckPauseProvider),
            underline: const SizedBox.shrink(),
            onChanged: (pause) {
              if (pause == null) return;
              ref
                  .read(settingsProvider.notifier)
                  .setChecklistRecheckPause(pause);
            },
            items: [
              for (final pause in ChecklistRecheckPause.values)
                DropdownMenuItem(
                  value: pause,
                  child: Text(
                    checklistRecheckPauseLabel(pause, l10n),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
      subtitle: Text(l10n.settings_manage_checklistRecheck_subtitle),
    );
  }
}
