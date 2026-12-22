import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The label of a rarity badge.
String rarityLabel(AppLocalizations l10n, SpeciesRarity rarity) =>
    switch (rarity) {
      SpeciesRarity.newSpecies => l10n.marineLife_rarity_new,
      SpeciesRarity.seenOnce => l10n.marineLife_rarity_seenOnce,
      SpeciesRarity.notSeenLately => l10n.marineLife_rarity_notSeenLately,
      SpeciesRarity.mastered => l10n.marineLife_rarity_mastered,
    };

/// The widest a tile grows before a grid adds a column: three columns on a
/// phone and four in the list pane at its default width (issue #5905).
const kSpeciesCardMaxWidth = 128.0;

/// One species as a compact tile (issue #5905): its picture, square, with
/// its name under it. Small enough that a screen holds a dozen, so the
/// scientific name, the dive count and most badges are left to the list
/// rows and the species' own page.
class SpeciesCard extends StatelessWidget {
  const SpeciesCard({
    super.key,
    required this.entry,
    required this.picture,
    this.rarity,
    this.firstSeenHere = false,
    this.selected = false,
    this.onTap,
  });

  final SeenSpecies entry;
  final SpeciesPicture picture;

  /// The species' rarity. Only New is drawn on a tile.
  final SpeciesRarity? rarity;

  /// Whether the group it shows in is where the species was first seen.
  final bool firstSeenHere;

  /// Whether it is the species open beside the list (a wide window).
  final bool selected;
  final VoidCallback? onTap;

  /// The picture's corners.
  static const _radius = BorderRadius.all(Radius.circular(Radii.r8));

  /// The width of the selection ring's outer, primary band.
  static const _ringWidth = 3.0;

  /// The width of the selection ring's inner, surface band.
  static const _innerRingWidth = 1.5;

  /// The inner band's corners, inside the outer band.
  static const _innerRadius = BorderRadius.all(
    Radius.circular(Radii.r8 - _ringWidth),
  );

  /// The lines every tile keeps for its name. Two, because many names share
  /// a first word and one line would hide the part that tells them apart.
  static const _nameLines = 2;

  static TextStyle _nameStyle(BuildContext context) => DefaultTextStyle.of(
    context,
  ).style.merge(Theme.of(context).textTheme.bodySmall);

  /// The height of the name's lines at the current text size.
  static double _nameHeight(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: List.filled(_nameLines, 'A').join('\n'),
        style: _nameStyle(context),
      ),
      maxLines: _nameLines,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      textHeightBehavior: DefaultTextStyle.of(context).textHeightBehavior,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  /// The height under a tile's square picture: a gap and the name's lines
  /// at the current text size. It measures text, so a grid measures it once
  /// per build and adds it to each cell's width, rather than in a layout
  /// callback that reruns on every scroll frame.
  static double captionHeight(BuildContext context) =>
      Spacing.s4 + _nameHeight(context);

  /// The height of a tile [width] wide: the square picture and its
  /// [captionHeight]. Every tile is this tall whatever its name, so a grid
  /// can lay them out without measuring each.
  static double heightFor(BuildContext context, double width) =>
      width + captionHeight(context);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final name = entry.species.localizedCommonName(l10n);
    final scientific = entry.species.scientificName?.trim();
    final badgeLabel = firstSeenHere
        ? l10n.marineLife_speciesPage_firstSeenHere
        : rarity == SpeciesRarity.newSpecies
        ? l10n.marineLife_rarity_new
        : null;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        // What the tile draws, and what it leaves out: the scientific name,
        // which tells apart species sharing a common name, and the dives.
        label: [
          name,
          if (scientific != null && scientific.isNotEmpty) scientific,
          l10n.marineLife_speciesPage_divesCount(entry.diveCount),
          ?badgeLabel,
        ].join(', '),
        child: Stack(
          children: [
            ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: _radius,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          SpeciesPictureView(
                            picture: picture,
                            category: entry.species.category,
                            targetSize: const Size.square(kSpeciesCardMaxWidth),
                          ),
                          if (badgeLabel != null)
                            PositionedDirectional(
                              top: _Badge.inset,
                              start: _Badge.inset,
                              end: _Badge.inset,
                              child: Align(
                                alignment: AlignmentDirectional.topStart,
                                child: _Badge(label: badgeLabel),
                              ),
                            ),
                          if (selected)
                            // Two bands, primary outside and the surface
                            // inside, so one of them stands out from
                            // whatever photo is under them.
                            DecoratedBox(
                              key: const ValueKey('species_plate_selected'),
                              decoration: BoxDecoration(
                                borderRadius: _radius,
                                border: Border.all(
                                  color: scheme.primary,
                                  width: _ringWidth,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(_ringWidth),
                                child: DecoratedBox(
                                  key: const ValueKey(
                                    'species_plate_selected_inner',
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: _innerRadius,
                                    border: Border.all(
                                      color: scheme.surface,
                                      width: _innerRingWidth,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.s4),
                  SizedBox(
                    height: _nameHeight(context),
                    child: Text(
                      name,
                      maxLines: _nameLines,
                      overflow: TextOverflow.ellipsis,
                      style: _nameStyle(context),
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap, borderRadius: _radius),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  /// The badge's distance from the picture's edges.
  static const inset = Spacing.s4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const ValueKey('species_tile_badge'),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s6,
          vertical: Spacing.s2,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}
