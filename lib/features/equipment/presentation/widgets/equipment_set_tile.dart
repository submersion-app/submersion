import 'package:flutter/material.dart';

import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/equipment/presentation/widgets/set_bundle_sections.dart';
import 'package:submersion/features/equipment/presentation/providers/set_bundle_providers.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

/// An equipment set's row: its name, default badge, item count and
/// description.
class EquipmentSetTile extends ConsumerWidget {
  const EquipmentSetTile({
    super.key,
    required this.set,
    required this.onTap,
    this.isSelected = false,
  });

  final EquipmentSet set;
  final VoidCallback onTap;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What the set applies: its own gear plus that of included sets, and
    // any lead and cylinders it carries (issue #4525). Until that loads, or
    // for a set with nothing, the row falls back to its own gear count.
    final summary = ref.watch(setBundleSummaryProvider(set.id)).valueOrNull;
    final bundleText = summary == null
        ? ''
        : setBundleSummaryText(
            context.l10n,
            (kg) => ref.watch(unitFormatterProvider).formatWeight(kg),
            gearCount: summary.gearCount,
            leadKg: summary.leadKg,
            cylinderCount: summary.cylinderCount,
          );
    final itemCountText = bundleText.isNotEmpty
        ? bundleText
        : set.itemCount == 1
        ? context.l10n.equipment_sets_itemCountSingular(set.itemCount)
        : context.l10n.equipment_sets_itemCountPlural(set.itemCount);
    // The count leads the description on one line rather than sitting
    // in a trailing chip: a ListTile lays trailing out at its natural
    // width first, and a chip there starves the set name (issue #2717).
    final description = markdownToPlainText(
      set.description,
    ).replaceAll('\n', ' ');
    final subtitleText = description.isEmpty
        ? itemCountText
        : set.itemCount > 0 || bundleText.isNotEmpty
        ? '$itemCountText · $description'
        : description;
    return EntityListItem(
      featureId: 'equipment',
      title: set.name,
      leading: const EntityListLeading(child: Icon(Icons.folder)),
      titleBadges: [
        if (set.isDefault)
          Chip(
            label: Text(context.l10n.equipment_sets_defaultBadge),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      ],
      subtitle: Text(
        subtitleText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      isSelected: isSelected,
      onTap: onTap,
      semanticsLabel: listItemLabel(title: set.name, subtitle: subtitleText),
    );
  }
}
