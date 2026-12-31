import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_section.dart';
import 'package:submersion/features/maps/presentation/providers/offline_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/offline_map_tiles_section.dart';
import 'package:submersion/features/settings/presentation/widgets/terrain_data_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Settings page for everything the app keeps for use without a connection:
/// downloaded map tile regions, then cached 3D terrain (bathymetry) data,
/// then the lakes kept for the lake map where the build offers it.
///
/// Each section owns its own actions and busy state; the page only stacks
/// them. Pull-to-refresh re-reads the tile figures, the only numbers here
/// that are measured rather than tracked by a running action.
class OfflineMapsPage extends ConsumerWidget {
  const OfflineMapsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.maps_offline_title)),
      body: RefreshIndicator(
        onRefresh: AppHaptics.of(context).refreshing(() async {
          ref.invalidate(cachedRegionsProvider);
          ref.invalidate(cacheStatsProvider);
          if (lakeMapOffered) {
            ref
              ..invalidate(lakeStorageUsageProvider)
              ..invalidate(lakeOfflineLakesProvider)
              ..invalidate(lakePartialDownloadsProvider);
          }
        }),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // One box, not a lazy list: each section holds state that must
            // outlive being scrolled out of view (the terrain section's busy
            // flags for an action still running, the tile section's
            // once-per-open store sweep), and a lazy list disposes children
            // far enough off screen.
            const SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [OfflineMapTilesSection(), TerrainDataSection()],
              ),
            ),
            // Lazy: a row for each lake on the device, which can be hundreds.
            // Every lake is found and downloaded in the site catalogue.
            if (lakeMapOffered) const LakeOfflineSection(),
            const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
          ],
        ),
      ),
    );
  }
}
