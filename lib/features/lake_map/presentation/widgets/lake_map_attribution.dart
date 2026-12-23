import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Credit for the depth data on screen: the survey and its licence holder,
/// as the manifest names them (swisstopo, Land Kaernten, ...).
class LakeMapAttribution extends StatelessWidget {
  const LakeMapAttribution({super.key, required this.sources});

  final List<LakeSource> sources;

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final credits = sources.map((s) => s.attribution).toSet().join(', ');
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
      child: Text(
        context.l10n.lakeMap_attribution(credits),
        style: theme.textTheme.labelSmall,
      ),
    );
  }
}
