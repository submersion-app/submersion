import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_editor.dart';

/// From this width the photo and the map share one row; narrower, the map
/// would be a sliver beside the photo, so it goes under it instead.
const double kSiteHeroSideBySideMinWidth = 520;

/// The map's height under the photo on a narrow pane: shorter than the
/// map card a site without a cover opens on, since the photo above it
/// already gives the page its top.
const double kSiteHeroStackedMapHeight = 160;

/// The seam between the photo and the map, in the card's own colour.
const double _seam = Spacing.s2;

/// The top of Site Details for a site with a cover photo (issue #5906): the
/// photo, with the site's name over it, and the map joined in one card.
///
/// Side by side on a wide pane, the photo taking two thirds and the map the
/// rest, both at the height the band alone would have across the full
/// width; on a narrow one the map sits flush under the photo. With no
/// [map] (a site with no coordinates) the photo takes the whole card.
class SiteHeroBand extends StatelessWidget {
  const SiteHeroBand({
    super.key,
    required this.cover,
    required this.title,
    this.map,
  });

  final MediaItem cover;

  /// The site's name, over the photo.
  final String title;

  /// The map preview, drawn to fill its share; null for none.
  final Widget? map;

  @override
  Widget build(BuildContext context) {
    final map = this.map;
    Widget band({double? height}) => CoverBand(
      item: cover,
      title: title,
      // The header below does not repeat the name, so it gets a second
      // line rather than being cut short.
      titleMaxLines: 2,
      height: height,
      onTap: () => openCoverPhoto(context, cover),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: map == null
          ? band()
          : LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                if (width < kSiteHeroSideBySideMinWidth) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      band(),
                      const SizedBox(height: _seam),
                      SizedBox(height: kSiteHeroStackedMapHeight, child: map),
                    ],
                  );
                }
                final height = CoverBand.heightFor(width);
                return SizedBox(
                  height: height,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: band(height: height)),
                      const SizedBox(width: _seam),
                      Expanded(child: map),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
