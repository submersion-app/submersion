import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_event.dart';
import 'package:submersion/features/change_log/presentation/change_log_labels.dart';
import 'package:submersion/features/change_log/presentation/providers/change_log_providers.dart';
import 'package:submersion/features/change_log/presentation/widgets/change_log_revert_sheet.dart';
import 'package:submersion/features/settings/presentation/widgets/conflict_reference_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';

/// Undo part of an entry that touched many dives, chosen by dive (issue
/// #5127): a Find species run over the logbook files one entry, and the
/// diver may want to take back only some dives of it. Shows nothing for an
/// entry about one dive.
///
/// What goes back are the entry's records under the dives chosen; the
/// entry shows as undone only once all of it went back, so the rest can be
/// undone later.
class ChangeLogUndoByDive extends ConsumerWidget {
  const ChangeLogUndoByDive({super.key, required this.operationId});

  final String operationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dives =
        ref.watch(changeLogEntryDivesProvider(operationId)).value ?? const [];
    if (dives.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: OutlinedButton(
        key: const ValueKey('change_log_undo_by_dive'),
        onPressed: () => _choose(context, ref, dives),
        child: Text(context.l10n.changeLog_undoByDive),
      ),
    );
  }

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    List<ChangeLogDiveShare> dives,
  ) async {
    final chosen = await showDialog<Set<ChangeLogRoot>>(
      context: context,
      builder: (_) => ChangeLogDivePickerDialog(dives: dives),
    );
    if (chosen == null || chosen.isEmpty || !context.mounted) return;
    await runChangeLogRevert(
      context,
      ref,
      plan: (service) => service.planOperation(
        operationId,
        onlyRoots: chosen,
        leaveOutUndone: true,
      ),
      bulk: true,
      bulkTitle: context.l10n.changeLog_undoByDive_confirmTitle(chosen.length),
    );
  }
}

/// The dives of an entry, each with a box to tick. Pops the roots ticked,
/// or null on Cancel.
class ChangeLogDivePickerDialog extends ConsumerStatefulWidget {
  const ChangeLogDivePickerDialog({super.key, required this.dives});

  final List<ChangeLogDiveShare> dives;

  @override
  ConsumerState<ChangeLogDivePickerDialog> createState() =>
      _ChangeLogDivePickerDialogState();
}

class _ChangeLogDivePickerDialogState
    extends ConsumerState<ChangeLogDivePickerDialog> {
  final _chosen = <ChangeLogRoot>{};

  /// Rows laid out at most, about this tall each: a long list scrolls
  /// inside the dialog, built only as far as it is seen.
  static const _rowHeight = 64.0;
  static const _maxHeight = 400.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dives = widget.dives;
    final all = _chosen.length == dives.length;
    return AlertDialog(
      title: Text(l.changeLog_undoByDive_title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CheckboxListTile(
              key: const ValueKey('change_log_undo_by_dive_all'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              tristate: true,
              value: all ? true : (_chosen.isEmpty ? false : null),
              onChanged: (_) => setState(() {
                if (all) {
                  _chosen.clear();
                } else {
                  _chosen.addAll([for (final d in dives) d.root]);
                }
              }),
              title: Text(l.common_selection_selectAllTooltip),
            ),
            const Divider(height: 1),
            // Flexible: a short screen gets a shorter list, never an
            // overflowing dialog.
            Flexible(
              child: SizedBox(
                height: (dives.length * _rowHeight).clamp(0, _maxHeight),
                child: ListView.builder(
                  itemCount: dives.length,
                  itemBuilder: (context, index) {
                    final dive = dives[index];
                    return CheckboxListTile(
                      key: ValueKey('change_log_undo_by_dive_${dive.root.id}'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _chosen.contains(dive.root),
                      onChanged: (on) => setState(() {
                        if (on ?? false) {
                          _chosen.add(dive.root);
                        } else {
                          _chosen.remove(dive.root);
                        }
                      }),
                      title: _DiveName(root: dive.root),
                      subtitle: Text(
                        l.changeLog_undoByDive_records(dive.records),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('change_log_undo_by_dive_go'),
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.of(context).pop(Set.of(_chosen)),
          child: Text(l.changeLog_undoByDive_go),
        ),
      ],
    );
  }
}

/// A dive's name, read when its row is first shown.
class _DiveName extends ConsumerWidget {
  const _DiveName({required this.root});

  final ChangeLogRoot root;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final name = ref.watch(changeLogRootNameProvider(root)).value;
    return Text(
      name != null && !name.isMissing
          ? conflictReferenceValue(l, ref.watch(unitFormatterProvider), name)
          : changeLogTableLabel(l, root.table),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
