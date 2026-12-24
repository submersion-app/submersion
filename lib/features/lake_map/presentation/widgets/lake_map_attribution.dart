import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Credit for the data on screen: the depth survey and its licence holder,
/// as the manifest names them (swisstopo, Land Kaernten, ...), and below it
/// the map imagery's own credit while the terrain drapes it.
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
    return Container(
      key: const ValueKey('lakeMapAttribution'),
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s6,
        vertical: Spacing.s2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(Radii.r4),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sources.isNotEmpty)
            Text(context.l10n.lakeMap_attribution(credits), style: style),
          if (imagery != null) Text(imagery, style: style),
        ],
      ),
    );
  }
}
