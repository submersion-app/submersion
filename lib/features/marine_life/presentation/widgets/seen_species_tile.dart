import 'package:flutter/material.dart';

import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The side of a row's square thumbnail (issue #5531).
const kSeenSpeciesThumbSize = EntityListItemStyle.detailedLeadingSize;

/// One row of the Species page: the newest tagged photo (or the category
/// avatar when there is none), the localized name, the scientific name, and
/// the sighting aggregates.
class SeenSpeciesTile extends ConsumerWidget {
  final SeenSpecies entry;

  /// The species' newest tagged photo, shown in place of the avatar.
  final MediaItem? cover;
  final VoidCallback? onTap;

  /// Drawn in place of the [cover] or category avatar: the species'
  /// picture (its cover or best crop) on the Species page (issue #5027).
  final Widget? leading;

  /// Whether it is the species open beside the list (a wide window).
  final bool selected;

  const SeenSpeciesTile({
    super.key,
    required this.entry,
    this.cover,
    this.onTap,
    this.leading,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final species = entry.species;
    final scientific = species.scientificName;
    final hasScientific = scientific != null && scientific.isNotEmpty;
    final diveCount = l10n.marineLife_speciesPage_divesCount(entry.diveCount);
    final lastSeen = l10n.marineLife_speciesPage_lastSeen(
      units.formatDate(entry.lastSeen),
    );

    final cover = this.cover;
    return EntityListItem(
      featureId: 'species',
      title: species.localizedCommonName(l10n),
      leading: EntityListLeading(
        shape: EntityListLeadingShape.roundedSquare,
        fill: Colors.transparent,
        child: SizedBox.square(
          key: const ValueKey('seen_species_thumb'),
          dimension: kSeenSpeciesThumbSize,
          child:
              leading ??
              (cover == null
                  ? SpeciesCategoryTile(category: species.category)
                  : MediaItemView(
                      item: cover,
                      thumbnail: true,
                      // The tile's size in points; the view asks in pixels.
                      targetSize: const Size.square(kSeenSpeciesThumbSize),
                    )),
        ),
      ),
      subtitle: hasScientific
          ? Text(
              scientific,
              style: const TextStyle(fontStyle: FontStyle.italic),
            )
          : null,
      stats: [
        EntityListStat(icon: Icons.scuba_diving, text: diveCount),
        EntityListStat(icon: Icons.event, text: lastSeen),
      ],
      isSelected: selected,
      onTap: onTap,
    );
  }
}
