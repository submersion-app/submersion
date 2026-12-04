import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_color.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_icon.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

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

  const SeenSpeciesTile({
    super.key,
    required this.entry,
    this.cover,
    this.onTap,
    this.leading,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final species = entry.species;
    final scientific = species.scientificName;
    final hasScientific = scientific != null && scientific.isNotEmpty;
    final counts = [
      l10n.marineLife_speciesPage_divesCount(entry.diveCount),
      l10n.marineLife_speciesPage_lastSeen(units.formatDate(entry.lastSeen)),
    ].join(' · ');

    final cover = this.cover;
    return ListTile(
      leading: leading != null
          ? ClipOval(child: SizedBox(width: 40, height: 40, child: leading))
          : cover == null
          ? CircleAvatar(
              backgroundColor: colorForSpeciesCategory(
                species.category,
                Theme.of(context).brightness,
              ),
              child: Icon(
                iconForSpeciesCategory(species.category),
                color: Colors.white,
              ),
            )
          : ClipOval(
              child: SizedBox(
                width: 40,
                height: 40,
                child: MediaItemView(
                  item: cover,
                  thumbnail: true,
                  // The tile's size in points; the view asks in pixels.
                  targetSize: const Size(40, 40),
                ),
              ),
            ),
      title: Text(species.localizedCommonName(l10n)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasScientific)
            Text(
              scientific,
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          Text(counts),
        ],
      ),
      isThreeLine: hasScientific,
      onTap: onTap,
    );
  }
}
