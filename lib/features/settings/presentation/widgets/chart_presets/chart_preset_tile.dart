import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_rule_summary.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The key of [id]'s drag handle on the Chart presets page.
Key chartPresetDragHandleKey(String id) => Key('chart-preset-drag-$id');

/// The square a row's drag handle, or the icon standing in for it on the
/// Default row, takes up: a comfortable touch target that keeps every row's
/// title on one line.
const double _leadingExtent = 40;

/// What ends a row in a view-only browser (issue #4165), where nothing can
/// be edited: the mark of a row that only opens a page.
const Widget _opensOnly = Icon(Icons.chevron_right);

/// A preset's subtitle: what picks it, then how many of its switches are on.
String _subtitle(BuildContext context, String rule, ChartPresetValues values) =>
    '$rule · '
    '${context.l10n.settings_chartPresets_shownCount(values.shownCount)}';

/// One named preset on the Chart presets page (issue #5504): a drag handle,
/// its name, its rule in words with how many switches are on, and edit and
/// delete buttons.
///
/// Lives inside a reorderable list: [index] is its position there, which
/// the drag handle reports when the diver starts a drag. A view-only
/// browser (issue #4165) gets the row without the handle and the buttons:
/// it can open a preset, not move, edit or remove one.
class ChartPresetTile extends StatelessWidget {
  const ChartPresetTile({
    super.key,
    required this.preset,
    required this.index,
    required this.onEdit,
    required this.onDelete,
  });

  final ChartPreset preset;
  final int index;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(
          start: Spacing.s4,
          end: Spacing.s16,
        ),
        leading: offersLogbookChanges
            ? ReorderableDragStartListener(
                key: chartPresetDragHandleKey(preset.id),
                index: index,
                child: Semantics(
                  label: l10n.settings_chartPresets_dragHandle(preset.name),
                  child: const SizedBox(
                    width: _leadingExtent,
                    height: _leadingExtent,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              )
            : SizedBox(
                width: _leadingExtent,
                height: _leadingExtent,
                child: Icon(
                  Icons.layers_outlined,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
        title: Text(preset.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          _subtitle(
            context,
            chartPresetRuleSummary(l10n, preset.rule),
            preset.values,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: onEdit,
        trailing: offersLogbookChanges
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: onEdit,
                    tooltip: l10n.settings_chartPresets_editTooltip,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: onDelete,
                    tooltip: l10n.settings_chartPresets_deleteTooltip,
                  ),
                ],
              )
            : _opensOnly,
      ),
    );
  }
}

/// The Default preset's row, always last: the diver's default switches,
/// used when no rule matches. It cannot be moved or deleted.
class DefaultChartPresetTile extends StatelessWidget {
  const DefaultChartPresetTile({
    super.key,
    required this.values,
    required this.onEdit,
  });

  final ChartPresetValues values;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(
        start: Spacing.s4,
        end: Spacing.s16,
      ),
      leading: SizedBox(
        width: _leadingExtent,
        height: _leadingExtent,
        child: Icon(
          Icons.show_chart,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      title: Text(l10n.settings_chartPresets_defaultName),
      subtitle: Text(
        _subtitle(context, l10n.settings_chartPresets_defaultSubtitle, values),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: onEdit,
      trailing: offersLogbookChanges
          ? IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: onEdit,
              tooltip: l10n.settings_chartPresets_editTooltip,
            )
          : _opensOnly,
    );
  }
}
