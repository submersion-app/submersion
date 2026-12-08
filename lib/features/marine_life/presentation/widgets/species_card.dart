import 'package:flutter/material.dart';

import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_plate_text.dart';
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

/// A plate's width over its height: a portrait tile (issue #5531).
const kSpeciesPlateAspect = 4 / 5;

/// How opaque the scrim behind a plate's text is. Chosen so white text on
/// it reaches 4.5:1 even over a white photo: the scrim composited on white
/// must be no lighter than about 47% grey.
const kSpeciesPlateScrimAlpha = 0.62;

/// The height of a plate [width] wide. The text never changes it: lines that
/// do not fit are dropped ([SpeciesPlateText]).
double speciesCardHeight(double width) => width / kSpeciesPlateAspect;

/// The colour behind a plate's text, from the theme's scrim.
Color speciesPlateScrim(ColorScheme scheme) =>
    scheme.scrim.withValues(alpha: kSpeciesPlateScrimAlpha);

/// One species as a field guide plate (issues #5027, #5531): its picture
/// filling the tile, a rarity badge at the top, and its names and dive
/// count over a dark fade at the bottom.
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
  final SpeciesRarity? rarity;

  /// Whether the group it shows in is where the species was first seen.
  final bool firstSeenHere;

  /// Whether it is the species open beside the list (a wide window).
  final bool selected;
  final VoidCallback? onTap;

  /// The fade above the text, where the scrim grows from clear.
  static const _fadeHeight = Spacing.s24;

  /// The plate's corners.
  static const _radius = BorderRadius.all(Radius.circular(Radii.r12));

  /// The width of the selection ring's outer, primary band.
  static const _ringWidth = 3.0;

  /// The width of the selection ring's inner, surface band.
  static const _innerRingWidth = 1.5;

  /// The inner band's corners, inside the outer band.
  static const _innerRadius = BorderRadius.all(
    Radius.circular(Radii.r12 - _ringWidth),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rarity = this.rarity;
    final scrim = speciesPlateScrim(scheme);
    final ink = blackOrWhiteOn(scrim.withValues(alpha: 1));
    final scientific = entry.species.scientificName;
    final badgeLabel = rarity == null ? null : rarityLabel(l10n, rarity);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        child: ClipRRect(
          borderRadius: _radius,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textRoom =
                  constraints.maxHeight -
                  (badgeLabel == null
                      ? 0
                      : _Badge.bottomEdge(context, badgeLabel) + Spacing.s4);
              return Stack(
                fit: StackFit.expand,
                children: [
                  SpeciesPictureView(
                    picture: picture,
                    category: entry.species.category,
                  ),
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [scrim.withValues(alpha: 0), scrim],
                            ),
                          ),
                          child: const SizedBox(height: _fadeHeight),
                        ),
                        ColoredBox(
                          color: scrim,
                          child: SpeciesPlateText(
                            name: entry.species.localizedCommonName(l10n),
                            scientificName:
                                scientific == null || scientific.isEmpty
                                ? null
                                : scientific,
                            divesLabel: l10n.marineLife_speciesPage_divesCount(
                              entry.diveCount,
                            ),
                            markerLabel: firstSeenHere
                                ? l10n.marineLife_speciesPage_firstSeenHere
                                : null,
                            color: ink,
                            maxHeight: textRoom - _fadeHeight > 0
                                ? textRoom - _fadeHeight
                                : 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (badgeLabel != null)
                    PositionedDirectional(
                      top: _Badge.inset,
                      start: _Badge.inset,
                      child: ConstrainedBox(
                        // Within the plate, however long the label.
                        constraints: BoxConstraints(
                          maxWidth: (constraints.maxWidth - 2 * _Badge.inset)
                              .clamp(0.0, double.infinity),
                        ),
                        child: _Badge(label: badgeLabel),
                      ),
                    ),
                  if (selected)
                    // Two bands, primary outside and the surface inside, so
                    // one of them stands out from whatever photo is under
                    // them.
                    IgnorePointer(
                      child: DecoratedBox(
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
                            key: const ValueKey('species_plate_selected_inner'),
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
                    ),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onTap),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  /// The badge's distance from the plate's top and start edges.
  static const inset = Spacing.s6;

  static const _padding = EdgeInsets.symmetric(
    horizontal: Spacing.s8,
    vertical: Spacing.s4,
  );

  /// The label's style as drawn: the ambient style merged with labelSmall.
  static TextStyle _style(BuildContext context) => DefaultTextStyle.of(
    context,
  ).style.merge(Theme.of(context).textTheme.labelSmall);

  /// How far down the plate the badge reaches, at the current text size.
  static double bottomEdge(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _style(context)),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      textHeightBehavior: DefaultTextStyle.of(context).textHeightBehavior,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return inset + _padding.vertical + height;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Padding(
        padding: _padding,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _style(context).copyWith(color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
