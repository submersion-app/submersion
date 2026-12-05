import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_value_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One catalogue model in a list: its maker and model, a line of its specs
/// in the diver's units, a tag when it is in the diver's gear, and, when
/// [onTick] is given, a box to add it to a comparison.
class CatalogueRecordRow extends ConsumerWidget {
  const CatalogueRecordRow({
    super.key,
    required this.record,
    required this.onTap,
    this.sortKey,
    this.inYourGear = false,
    this.ticked = false,
    this.onTick,
    this.selected = false,
  });

  final EquipmentCatalogueRecord record;
  final VoidCallback onTap;

  /// The key the list is sorted by, shown first among the specs.
  final String? sortKey;
  final bool inYourGear;
  final bool ticked;

  /// Null hides the box (pick mode, and the similar models list).
  final ValueChanged<bool>? onTick;

  /// The row whose model a wide window shows beside the list.
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final name = '${record.manufacturer} ${record.model}';
    final specs = catalogueSpecLine(l10n, units, record, sortKey: sortKey);
    return ListTile(
      selected: selected,
      // Selection is a fill (ui-conventions), as in the type picker.
      selectedTileColor: theme.colorScheme.secondaryContainer,
      onTap: onTap,
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: specs.isEmpty && !inYourGear
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (specs.isNotEmpty)
                  Text(specs, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (inYourGear)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.s4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: Spacing.s4),
                        Text(
                          l10n.equipment_catalogueBrowser_inYourGear,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      trailing: onTick == null
          ? null
          : Checkbox(
              key: ValueKey('catalogue-tick-${record.id}'),
              value: ticked,
              semanticLabel: l10n.equipment_catalogueBrowser_compareTick(name),
              onChanged: (value) => onTick!(value ?? false),
            ),
    );
  }
}
