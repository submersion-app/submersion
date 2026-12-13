import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/slippy_tiles.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';

/// The fill a dive row's text colours are chosen against over its map: the
/// darkening below makes the tile read as this near-black navy.
const Color kDiveMapTextBase = AppColors.diveMapBase;

/// The map tile URL for [lat], [lng] at [zoom], through the shared
/// slippy-map conversion.
String diveMapTileUrl(double lat, double lng, int zoom, MapStyle style) {
  final tile = slippyTileOf(lat, lng, zoom);
  return MapTileConfig.tileUrl(style, zoom, tile.x, tile.y);
}

/// A dive row's content over a cached static map tile of its site, darkened
/// towards the bottom so the row's light text reads over any tile.
class DiveMapBackground extends StatelessWidget {
  const DiveMapBackground({
    super.key,
    required this.tileUrl,
    required this.child,
  });

  final String tileUrl;
  final Widget child;

  static const List<double> _scrimAlphas = [0.4, 0.5, 0.7, 0.85];

  @override
  Widget build(BuildContext context) {
    const blank = ColoredBox(color: kDiveMapTextBase);
    return Stack(
      children: [
        Positioned.fill(
          child: CachedNetworkImage(
            imageUrl: tileUrl,
            httpHeaders: const {
              'User-Agent': 'Submersion Dive Log App (app.submersion)',
            },
            fit: BoxFit.cover,
            fadeInDuration: Duration.zero,
            placeholder: (_, _) => blank,
            errorWidget: (_, _, _) => blank,
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.3, 0.7, 1.0],
                colors: [
                  for (final alpha in _scrimAlphas)
                    AppColors.mapScrim.withValues(alpha: alpha),
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// A detailed dive row's trailing block: the date line over the mini
/// profile. The date may take two lines rather than lose its time.
class DiveRowTrailing extends StatelessWidget {
  const DiveRowTrailing({super.key, required this.date, this.chart});

  final String date;
  final Widget? chart;

  /// The mini profile's box.
  static const Size chartSize = Size(96, 40);

  @override
  Widget build(BuildContext context) {
    final colors = EntityListItemColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          date,
          textAlign: TextAlign.end,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.secondaryText),
        ),
        if (chart case final chart?) ...[
          const SizedBox(height: Spacing.s4),
          SizedBox.fromSize(size: chartSize, child: chart),
        ],
      ],
    );
  }
}

/// A detailed dive row's configurable extra fields, as "label: value" pairs
/// in two columns, or one on a narrow row.
class DiveRowExtraFields extends StatelessWidget {
  const DiveRowExtraFields({
    super.key,
    required this.fields,
    required this.valueOf,
    required this.units,
  });

  final List<DiveField> fields;
  final dynamic Function(DiveField field) valueOf;
  final UnitFormatter units;

  /// Below this width the pairs stack in one column.
  static const double _twoColumnMinWidth = 250;

  @override
  Widget build(BuildContext context) {
    final colors = EntityListItemColors.of(context);
    final style = Theme.of(context).textTheme.labelSmall;
    return LayoutBuilder(
      builder: (context, constraints) {
        final oneColumn = constraints.maxWidth < _twoColumnMinWidth;
        final width = oneColumn
            ? constraints.maxWidth
            : (constraints.maxWidth - Spacing.s16) / 2;
        return Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s4,
          children: [
            for (final field in fields)
              SizedBox(
                width: width,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${field.localizedShortLabel(context.l10n)}: ',
                      style: style?.copyWith(
                        color: colors.secondaryText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        field.formatValue(valueOf(field), units),
                        style: style?.copyWith(color: colors.primaryText),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
