import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show TranslucentPointer;

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_input.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Credit for the data on screen: the depth survey and its licence holder,
/// as the manifest names them (swisstopo, Land Kaernten, ...), and below it
/// the map imagery's own credit while the terrain drapes it. A tap opens
/// the source sheet with each survey's licence and dataset (issue #6003);
/// drags, pinches and the wheel go through to the terrain, since a long
/// credit covers a good part of it on a phone.
class LakeMapAttribution extends StatelessWidget {
  const LakeMapAttribution({
    super.key,
    required this.sources,
    this.imageryCredit,
  });

  final List<LakeSource> sources;

  /// The tile server's credit line, as the 2D maps show it; null while the
  /// terrain shows depth colours only.
  final String? imageryCredit;

  @override
  Widget build(BuildContext context) {
    final imagery = imageryCredit;
    if (sources.isEmpty && imagery == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final credits = sources.map((s) => s.attribution).toSet().join(', ');
    final style = theme.textTheme.labelSmall;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s6,
        vertical: Spacing.s2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sources.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    context.l10n.lakeMap_attribution(credits),
                    style: style,
                  ),
                ),
                const SizedBox(width: Spacing.s4),
                Icon(
                  Icons.info_outline,
                  size: style?.fontSize,
                  color: style?.color,
                ),
              ],
            ),
          if (imagery != null) Text(imagery, style: style),
        ],
      ),
    );
    final credit = Material(
      key: const ValueKey('lakeMapAttribution'),
      color: theme.colorScheme.surface.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(Radii.r4),
      clipBehavior: Clip.antiAlias,
      child: sources.isEmpty
          ? content
          : Semantics(
              button: true,
              hint: context.l10n.lakeMap_sources_show,
              child: InkWell(
                onTap: () => showLakeSourceSheet(context, sources),
                child: content,
              ),
            ),
    );
    // With no source to open, every touch goes through to the terrain; else
    // the terrain below gets them as well, and only a tap stays here.
    return sources.isEmpty
        ? IgnorePointer(child: credit)
        : TranslucentPointer(child: LakeTapKeeper(child: credit));
  }
}
