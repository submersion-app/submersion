import 'package:flutter/material.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/widgets/dive_type_favourite_button.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';

/// The key of [id]'s drag handle on the Dive types page (issue #5418).
Key diveTypeDragHandleKey(String id) => Key('dive-type-drag-$id');

/// One row of the Dive types page: a drag handle, the type's name, and its
/// favourite star, short-name preview, and either a Show switch (built-in) or
/// a delete button (custom).
///
/// Lives inside a reorderable list: [index] is its position there, which
/// the drag handle reports when the diver starts a drag.
class DiveTypeTile extends StatelessWidget {
  const DiveTypeTile({
    super.key,
    required this.diveType,
    required this.index,
    required this.isHidden,
    required this.onEdit,
    required this.onDelete,
    required this.onShownChanged,
  });

  final DiveTypeEntity diveType;
  final int index;

  /// Whether this built-in is hidden from the pickers (issue #401). A hidden
  /// built-in stays listed so it can be shown again; only its text and icon
  /// dim, and the switch stays usable.
  final bool isHidden;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onShownChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final isCustom = !diveType.isBuiltIn;
    // Previewed here so a diver knows what a header badge collapses their
    // selection to: the fixed translated abbreviation for a built-in type
    // (see builtInDiveTypeShortName), or the diver's own short name for a
    // custom one. Hidden when there's nothing to preview: no short name set,
    // or (for a built-in) identical to the full name (e.g. English "Wreck").
    final fullName = diveType.localizedName(l10n);
    final customShort = isCustom ? diveType.shortName?.trim() : null;
    final builtInShort = isCustom
        ? null
        : builtInDiveTypeShortName(l10n, diveType.id);
    final shortName = isCustom
        ? (customShort?.isNotEmpty == true ? customShort : null)
        : (builtInShort == fullName ? null : builtInShort);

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
              key: diveTypeDragHandleKey(diveType.id),
              index: index,
              child: Semantics(
                label: l10n.diveTypes_order_dragHandle(fullName),
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.drag_handle),
                ),
              ),
            ),
            Icon(
              isCustom ? Icons.label_outline : Icons.label,
              color: isHidden
                  ? theme.disabledColor
                  : isCustom
                  ? theme.colorScheme.secondary
                  : theme.colorScheme.primary,
            ),
          ],
        ),
        title: Text(fullName),
        subtitle: Text(
          isCustom ? l10n.diveTypes_custom : l10n.diveTypes_builtIn,
        ),
        onTap: onEdit,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Starred types lead the dive type pickers (issue #4413); this
            // page shows the diver's own order.
            DiveTypeFavouriteButton(
              diveTypeId: diveType.id,
              diveTypeName: fullName,
            ),
            if (shortName != null) ...[
              DiveTypeBadge(label: shortName),
              if (isCustom) const SizedBox(width: Spacing.s8),
            ],
            if (isCustom)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
                tooltip: l10n.diveTypes_deleteTooltip,
              )
            else
              BuiltInShowSwitch(
                switchKey: builtInShowSwitchKey(
                  BuiltInCatalog.diveTypes,
                  diveType.id,
                ),
                shown: !isHidden,
                onChanged: onShownChanged,
              ),
          ],
        ),
      ),
    );
  }
}
