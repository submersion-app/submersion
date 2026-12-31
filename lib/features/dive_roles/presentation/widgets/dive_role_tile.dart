import 'package:flutter/material.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';

/// The key of [id]'s drag handle on the Dive roles page (issue #5581).
Key diveRoleDragHandleKey(String id) => Key('dive-role-drag-$id');

/// One row of the Dive roles page: a drag handle, the role's name, whether
/// it is built-in or custom, and either a Show switch (built-in) or rename
/// and delete buttons (custom).
///
/// Lives inside a reorderable list: [index] is its position there, which
/// the drag handle reports when the diver starts a drag.
class DiveRoleTile extends StatelessWidget {
  const DiveRoleTile({
    super.key,
    required this.role,
    required this.index,
    required this.isHidden,
    required this.onRename,
    required this.onDelete,
    required this.onShownChanged,
  });

  final DiveRole role;
  final int index;

  /// Whether this built-in is hidden from the pickers (issue #401). A hidden
  /// built-in stays listed so it can be shown again; only its text and icon
  /// dim, and the switch stays usable.
  final bool isHidden;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final ValueChanged<bool> onShownChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final isCustom = !role.isBuiltIn;
    final name = role.localizedName(l10n);

    return Material(
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(
          start: Spacing.s4,
          end: Spacing.s16,
        ),
        textColor: isHidden ? theme.disabledColor : null,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReorderableDragStartListener(
              key: diveRoleDragHandleKey(role.id),
              index: index,
              child: Semantics(
                label: l10n.diveRoles_order_dragHandle(name),
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.drag_handle),
                ),
              ),
            ),
            Icon(
              isCustom ? Icons.group_outlined : Icons.groups,
              color: isHidden
                  ? theme.disabledColor
                  : isCustom
                  ? theme.colorScheme.secondary
                  : theme.colorScheme.primary,
            ),
          ],
        ),
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          isCustom ? l10n.diveRoles_custom : l10n.diveRoles_builtIn,
        ),
        onTap: isCustom ? onRename : null,
        trailing: isCustom
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: onRename,
                    tooltip: l10n.diveRoles_renameTooltip,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: onDelete,
                    tooltip: l10n.diveRoles_deleteTooltip,
                  ),
                ],
              )
            : BuiltInShowSwitch(
                switchKey: builtInShowSwitchKey(
                  BuiltInCatalog.diveRoles,
                  role.id,
                ),
                shown: !isHidden,
                onChanged: onShownChanged,
              ),
      ),
    );
  }
}
