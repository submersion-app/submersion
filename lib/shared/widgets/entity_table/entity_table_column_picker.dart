import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/constants/entity_field.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';

/// The provider type backing an entity table's column configuration.
///
/// Every entity table declares its provider with this shape, so the picker can
/// accept any of them behind a single type parameter.
typedef EntityTableConfigProvider<F extends EntityField> =
    StateNotifierProvider<
      EntityTableConfigNotifier<F>,
      EntityTableViewConfig<F>
    >;

/// Shows the [EntityTableColumnPicker] as a modal bottom sheet.
///
/// Takes the config provider itself rather than a config value: the sheet
/// subscribes to it, so pin, add, remove, and reorder are reflected while the
/// sheet stays open.
void showEntityTableColumnPicker<F extends EntityField>(
  BuildContext context, {
  required EntityTableConfigProvider<F> configProvider,
  required EntityFieldAdapter<dynamic, F> adapter,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => EntityTableColumnPicker<F>(
      configProvider: configProvider,
      adapter: adapter,
    ),
  );
}

/// Generic bottom sheet that lets users toggle column visibility and reorder
/// columns for any entity table.
///
/// Top section: reorderable list of visible columns with pin/remove controls.
/// Bottom section: available fields grouped by category with add buttons.
class EntityTableColumnPicker<F extends EntityField> extends ConsumerWidget {
  final EntityTableConfigProvider<F> configProvider;
  final EntityFieldAdapter<dynamic, F> adapter;

  const EntityTableColumnPicker({
    super.key,
    required this.configProvider,
    required this.adapter,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(configProvider);
    final notifier = ref.read(configProvider.notifier);
    final theme = Theme.of(context);
    final visibleFields = config.columns.map((c) => c.field).toSet();

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            // Handle bar
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.4,
                    ),
                    borderRadius: BorderRadius.circular(Radii.r2),
                  ),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.columnConfig_columns,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(context.l10n.columnConfig_done),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // Content
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  // Visible columns (reorderable)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.s16,
                      Spacing.s12,
                      Spacing.s16,
                      Spacing.s4,
                    ),
                    child: Text(
                      context.l10n.columnConfig_visibleColumns.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  ReorderableListView.builder(
                    onReorderStart: AppHaptics.of(context).reorderLifted,
                    onReorderEnd: AppHaptics.of(context).reorderDropped,

                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: config.columns.length,
                    onReorderItem: notifier.reorderColumn,
                    itemBuilder: (context, index) {
                      final col = config.columns[index];
                      return ListTile(
                        key: ValueKey(col.field.name),
                        dense: true,
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_handle),
                        ),
                        title: Text(
                          col.field.localizedDisplayName(context.l10n),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                col.isPinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 18,
                              ),
                              visualDensity: VisualDensity.compact,
                              tooltip: col.isPinned
                                  ? context.l10n.common_action_unpin
                                  : context.l10n.common_action_pin,
                              onPressed: () => notifier.togglePin(col.field),
                            ),
                            if (!col.isPinned)
                              IconButton(
                                icon: const Icon(
                                  Icons.remove_circle_outline,
                                  size: 18,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: context.l10n.common_action_remove,
                                onPressed: () =>
                                    notifier.toggleColumn(col.field),
                              ),
                          ],
                        ),
                      );
                    },
                  ),

                  const Divider(height: 1),

                  // Available fields (grouped by category)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.s16,
                      Spacing.s12,
                      Spacing.s16,
                      Spacing.s4,
                    ),
                    child: Text(
                      context.l10n.columnConfig_availableFields.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  for (final entry in adapter.fieldsByCategory.entries)
                    _AvailableCategorySection<F>(
                      categoryName: entry.key,
                      fields: entry.value,
                      visibleFields: visibleFields,
                      onAdd: notifier.toggleColumn,
                    ),

                  const SizedBox(height: Spacing.s32),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Renders a category header followed by add-buttons for each hidden field
/// in that category. Skipped entirely when all fields are already visible.
class _AvailableCategorySection<F extends EntityField> extends StatelessWidget {
  const _AvailableCategorySection({
    required this.categoryName,
    required this.fields,
    required this.visibleFields,
    required this.onAdd,
  });

  final String categoryName;
  final List<F> fields;
  final Set<EntityField> visibleFields;
  final void Function(F field) onAdd;

  @override
  Widget build(BuildContext context) {
    final hiddenFields = fields
        .where((f) => !visibleFields.contains(f))
        .toList();
    if (hiddenFields.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s12,
            Spacing.s16,
            Spacing.s4,
          ),
          child: Text(
            localizedFieldCategory(context.l10n, categoryName).toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.8,
            ),
          ),
        ),
        for (final field in hiddenFields)
          ListTile(
            dense: true,
            leading: field.icon != null ? Icon(field.icon, size: 18) : null,
            title: Text(field.localizedDisplayName(context.l10n)),
            trailing: IconButton(
              icon: const Icon(Icons.add_circle_outline, size: 18),
              visualDensity: VisualDensity.compact,
              tooltip: context.l10n.common_action_add,
              onPressed: () => onAdd(field),
            ),
          ),
      ],
    );
  }
}
