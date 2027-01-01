import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';

/// Whether a computer is only carried as a backup (issue #6410): merging its
/// dives into another computer's then leaves out the cylinders only it lists.
///
/// [shown] is the mark to show; [onChanged], null while the page is locked
/// or the card closed, takes a new one. [onRemovePast] cleans up the dives
/// merged before, so it is offered only while the saved mark, [stored], is
/// on and the card holds no other. [removePastBlocked] says why it cannot
/// run now, as on a locked page.
class DiveComputerBackupCard extends StatelessWidget {
  const DiveComputerBackupCard({
    super.key,
    required this.shown,
    required this.stored,
    this.onChanged,
    this.onRemovePast,
    this.removePastBlocked,
  });

  final bool shown;
  final bool stored;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onRemovePast;
  final String? removePastBlocked;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const ValueKey('dive_computer_backup'),
            title: Text(
              l10n.diveComputer_backup_title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(l10n.diveComputer_backup_subtitle),
            value: shown,
            onChanged: onChanged,
          ),
          if (onRemovePast case final removePast? when stored && shown)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                Spacing.s8,
                0,
                Spacing.s8,
                Spacing.s8,
              ),
              child: RecordOperationButton(
                reason: removePastBlocked,
                onPressed: removePast,
                builder: (onPressed) => TextButton(
                  key: const ValueKey('backup_remove_past'),
                  onPressed: onPressed,
                  child: Text(l10n.diveComputer_backup_removePast),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
