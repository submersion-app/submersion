import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_strip_tiles.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The side of a tile on the sheet: larger than the strip's, since the
/// sheet is where a cover is chosen.
const _tileSide = 96.0;

/// What the diver chose in the cover sheet (issue #5771).
sealed class SpeciesCoverChoice extends Equatable {
  const SpeciesCoverChoice();

  @override
  List<Object?> get props => const [];
}

/// One of the species' own tiles: a crop when [identificationId] is set,
/// else the whole photo.
class CoverFromTile extends SpeciesCoverChoice {
  const CoverFromTile({required this.mediaId, this.identificationId});

  final String mediaId;
  final String? identificationId;

  @override
  List<Object?> get props => [mediaId, identificationId];
}

/// A picture from the photo library or a file.
class CoverFromOutside extends SpeciesCoverChoice {
  const CoverFromOutside();
}

/// No chosen cover: the app's own pick stands for the species.
class CoverAutomatic extends SpeciesCoverChoice {
  const CoverAutomatic();
}

/// Opens the sheet that swaps a species' cover: its [entries] (the strip's
/// tiles, the cover first), a picture from outside when
/// [canAddFromOutside] (a browser links no new media, issue #4121), and the
/// app's own pick when [hasCover]. Null when dismissed.
Future<SpeciesCoverChoice?> showSpeciesCoverSheet(
  BuildContext context, {
  required List<SpeciesStripEntry> entries,
  required bool hasCover,
  required bool canAddFromOutside,
}) => showModalBottomSheet<SpeciesCoverChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => _SpeciesCoverSheet(
    entries: entries,
    hasCover: hasCover,
    canAddFromOutside: canAddFromOutside,
  ),
);

class _SpeciesCoverSheet extends StatelessWidget {
  const _SpeciesCoverSheet({
    required this.entries,
    required this.hasCover,
    required this.canAddFromOutside,
  });

  final List<SpeciesStripEntry> entries;
  final bool hasCover;
  final bool canAddFromOutside;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    void choose(SpeciesCoverChoice choice) => Navigator.of(context).pop(choice);
    return ConstrainedBox(
      // At most most of the screen, so the page above still shows and the
      // actions below the tiles are always in reach.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s12,
            ),
            child: Text(
              l10n.marineLife_coverSheet_title,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (entries.isNotEmpty)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
                child: Wrap(
                  spacing: Spacing.s6,
                  runSpacing: Spacing.s6,
                  children: [
                    for (final (index, entry) in entries.indexed)
                      _tile(
                        context,
                        entry,
                        index + 1,
                        entries.length,
                        () => choose(
                          CoverFromTile(
                            mediaId: entry.mediaId,
                            identificationId: entry.crop?.identificationId,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: Spacing.s8),
          if (canAddFromOutside)
            ListTile(
              key: const ValueKey('species_cover_sheet_outside'),
              leading: const Icon(Icons.add_photo_alternate_outlined),
              title: Text(l10n.marineLife_coverSheet_fromOutside),
              onTap: () => choose(const CoverFromOutside()),
            ),
          if (hasCover)
            ListTile(
              key: const ValueKey('species_cover_sheet_automatic'),
              leading: const Icon(Icons.auto_awesome_outlined),
              title: Text(l10n.marineLife_coverSheet_automatic),
              onTap: () => choose(const CoverAutomatic()),
            ),
          const SizedBox(height: Spacing.s8),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    SpeciesStripEntry entry,
    int position,
    int count,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Semantics(
      button: true,
      selected: entry.isCover,
      // Which picture it is, so a screen reader can tell them apart; the
      // cover says so, the rest say what a tap does.
      label: l10n.marineLife_coverSheet_tileLabel(position, count),
      value: entry.isCover ? l10n.marineLife_speciesDetail_cover : null,
      hint: entry.isCover ? null : l10n.marineLife_speciesDetail_useAsCover,
      child: InkWell(
        key: ValueKey('species_cover_sheet_tile_${entry.key}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.r8),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.r8),
            border: entry.isCover
                ? Border.all(color: scheme.primary, width: 3)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.r8),
            child: SizedBox.square(
              dimension: _tileSide,
              child: SpeciesStripThumb(entry: entry),
            ),
          ),
        ),
      ),
    );
  }
}
