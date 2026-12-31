import 'dart:async';

import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/maps/data/services/tile_cache_service.dart';
import 'package:submersion/features/maps/domain/entities/cached_region.dart';
import 'package:submersion/features/maps/presentation/pages/region_picker_page.dart';
import 'package:submersion/features/maps/presentation/providers/offline_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/offline_maps_section_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Offline Maps page's section for downloaded map tile regions.
///
/// Displays cache statistics, active download progress, and a list of
/// downloaded regions. Allows users to download a new region, delete
/// individual regions, or clear all cached map tiles.
///
/// Its actions live here rather than in the page's app bar or a floating
/// button: the page also holds 3D terrain data, which "clear all" does not
/// touch, and page-wide chrome would read as covering both.
class OfflineMapTilesSection extends ConsumerStatefulWidget {
  const OfflineMapTilesSection({super.key});

  @override
  ConsumerState<OfflineMapTilesSection> createState() =>
      _OfflineMapTilesSectionState();
}

class _OfflineMapTilesSectionState
    extends ConsumerState<OfflineMapTilesSection> {
  static final LoggerService _log = LoggerService.forClass(
    OfflineMapTilesSection,
  );

  @override
  void initState() {
    super.initState();
    // A region store whose region row is gone holds tiles nothing in the app
    // can reach, which is the leak this section's delete button exists to
    // prevent. Opening the page is the moment the app both knows every
    // region that exists and is about to report storage, so the sweep runs
    // here rather than needing a startup maintenance host, which this app has
    // twice tried and abandoned. Not awaited: nothing on screen depends on it.
    unawaited(_pruneOrphanStores());
  }

  Future<void> _pruneOrphanStores() async {
    try {
      final reclaimed = await ref
          .read(cachedRegionsNotifierProvider.notifier)
          .pruneOrphanStores();
      // The totals on screen were measured before the sweep ran, so they still
      // count bytes that are now gone. Only when something was actually
      // deleted, to avoid a second round of backend reads on every open.
      if (reclaimed > 0 && mounted) {
        ref.invalidate(cacheStatsProvider);
      }
    } catch (e, st) {
      // Housekeeping: a failure here leaves the tiles where they were and is
      // retried the next time the page opens, so it must not reach the diver.
      _log.warning('Orphaned region store sweep failed: $e', stackTrace: st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final regionsAsync = ref.watch(cachedRegionsProvider);
    final cacheStatsAsync = ref.watch(cacheStatsProvider);
    final downloadState = ref.watch(downloadProgressProvider);
    // Which regions own their tiles is a question only the tile cache can
    // answer: null until it resolves, and empty if it cannot answer at all,
    // so a region is never claimed to own tiles that were never proven.
    final regionStoreIdsAsync = ref.watch(regionStoreIdsProvider);
    final regionStoreIds = regionStoreIdsAsync.hasError
        ? const <String>{}
        : regionStoreIdsAsync.valueOrNull;

    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfflineMapsSectionHeader(context.l10n.maps_offline_section_tiles),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cache statistics card
              cacheStatsAsync.when(
                data: (stats) => _buildStatsCard(context, stats),
                loading: () => const Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
                error: (e, _) => Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      context.l10n.maps_offline_errorLoadingStats(e.toString()),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Download progress (if active)
              if (downloadState.isDownloading) ...[
                _buildDownloadProgressCard(context, ref, downloadState),
                const SizedBox(height: 16),
              ],

              // Downloaded regions header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.l10n.maps_offline_downloadedRegions,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: context.l10n.maps_offline_refresh,
                    onPressed: () {
                      ref.invalidate(cachedRegionsProvider);
                      ref.invalidate(cacheStatsProvider);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Regions list
              regionsAsync.when(
                data: (regions) => regions.isEmpty
                    ? _buildEmptyState(context)
                    : Column(
                        children: regions
                            .map(
                              (r) =>
                                  _buildRegionTile(context, r, regionStoreIds),
                            )
                            .toList(),
                      ),
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                ),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(context.l10n.maps_offline_error(e.toString())),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Tile actions
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: Text(context.l10n.maps_offline_downloadNewRegion),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const RegionPickerPage(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.delete_sweep_outlined),
                      title: Text(context.l10n.maps_offline_clearAllTiles),
                      onTap: () => _showClearCacheDialog(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatsCard(BuildContext context, CacheStats stats) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.storage, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Text(
                  context.l10n.maps_offline_cacheStatistics,
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    context,
                    icon: Icons.grid_view,
                    label: context.l10n.maps_offline_tiles,
                    value: stats.tileCount.toString(),
                  ),
                ),
                Expanded(
                  child: _buildStatItem(
                    context,
                    icon: Icons.data_usage,
                    label: context.l10n.maps_offline_size,
                    value: stats.formattedSize,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    context,
                    icon: Icons.check_circle_outline,
                    label: context.l10n.maps_offline_cacheHits,
                    value: stats.hits.toString(),
                  ),
                ),
                Expanded(
                  child: _buildStatItem(
                    context,
                    icon: Icons.cancel_outlined,
                    label: context.l10n.maps_offline_cacheMisses,
                    value: stats.misses.toString(),
                  ),
                ),
              ],
            ),
            if (stats.hits + stats.misses > 0) ...[
              const SizedBox(height: 12),
              Semantics(
                label: context.l10n.maps_offline_cacheHitRateAccessibility(
                  stats.hitRate.toStringAsFixed(1),
                ),
                child: LinearProgressIndicator(
                  value: stats.hitRate / 100,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                context.l10n.maps_offline_hitRate(
                  stats.hitRate.toStringAsFixed(1),
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);

    return Semantics(
      label: statLabel(name: label, value: value),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(
              icon,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadProgressCard(
    BuildContext context,
    WidgetRef ref,
    DownloadState state,
  ) {
    final theme = Theme.of(context);
    final progressPercent = state.progress.clamp(0.0, 100.0);
    final notifier = ref.read(downloadProgressProvider.notifier);

    return Semantics(
      label: context.l10n.maps_offline_downloadingAccessibility(
        state.regionName ?? context.l10n.maps_offline_region,
        progressPercent.toStringAsFixed(1),
        state.downloadedTiles,
        state.totalTiles,
      ),
      liveRegion: true,
      child: Card(
        margin: EdgeInsets.zero,
        color: theme.colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.downloading,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.l10n.maps_offline_downloading(
                        state.regionName ?? context.l10n.maps_offline_region,
                      ),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.cancel,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                    tooltip: context.l10n.maps_offline_cancelDownload,
                    onPressed: () => notifier.cancelDownload(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: progressPercent / 100,
                backgroundColor: theme.colorScheme.onPrimaryContainer
                    .withValues(alpha: 0.2),
                color: theme.colorScheme.onPrimaryContainer,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${progressPercent.toStringAsFixed(1)}%',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    context.l10n.maps_offline_tilesProgress(
                      state.downloadedTiles,
                      state.totalTiles,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
              // The tiles are done and the region's depth is being saved
              // (issue #5356): without this the card would sit at 100%.
              if (state.depthSquaresTotal > 0) ...[
                const SizedBox(height: Spacing.s4),
                Text(
                  context.l10n.maps_offline_depthProgress(
                    state.depthSquaresDone,
                    state.depthSquaresTotal,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
              if (state.tilesPerSecond > 0) ...[
                const SizedBox(height: 4),
                Text(
                  context.l10n.maps_offline_tilesPerSecond(
                    state.tilesPerSecond.toStringAsFixed(1),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer.withValues(
                      alpha: 0.7,
                    ),
                  ),
                ),
              ],
              if (state.failedTiles > 0) ...[
                const SizedBox(height: 4),
                Text(
                  context.l10n.maps_offline_failedTiles(state.failedTiles),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.map_outlined,
                size: 64,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.5,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.maps_offline_noRegions,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.maps_offline_noRegionsDescription,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.7,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The size to show for [region].
  ///
  /// A region that owns its tiles reports a size measured from its own store.
  /// A region downloaded before per-region stores carries a size that was
  /// never measured (a flat 20 KiB per tile that had never read the cache),
  /// and its tiles cannot be told apart from any other legacy region's, so
  /// there is nothing honest to show but "unknown".
  ///
  /// [regionStoreIds] is null while that list is still loading, which is
  /// neither answer yet and says so in words: this string is read aloud by
  /// screen readers as part of the tile's label, so a bare ellipsis would be
  /// both unlocalized and meaningless to hear.
  String _sizeLabel(
    BuildContext context,
    CachedRegion region,
    Set<String>? regionStoreIds,
  ) {
    if (regionStoreIds == null) return context.l10n.common_label_loading;
    return regionStoreIds.contains(region.id)
        ? region.formattedSize
        : context.l10n.maps_offline_sizeUnknown;
  }

  Widget _buildRegionTile(
    BuildContext context,
    CachedRegion region,
    Set<String>? regionStoreIds,
  ) {
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final size = _sizeLabel(context, region, regionStoreIds);

    return Semantics(
      label: listItemLabel(
        title: region.name,
        subtitle: context.l10n.maps_offline_regionSubtitle(
          size,
          region.tileCount,
          region.minZoom,
          region.maxZoom,
        ),
      ),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Icon(Icons.map, color: theme.colorScheme.onPrimaryContainer),
          ),
          title: Text(region.name),
          subtitle: Text(
            context.l10n.maps_offline_regionInfo(
              size,
              region.tileCount,
              region.minZoom,
              region.maxZoom,
            ),
          ),
          trailing: IconButton(
            icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
            tooltip: context.l10n.maps_offline_deleteRegion(region.name),
            onPressed: () =>
                _confirmDeleteRegion(context, region, regionStoreIds),
          ),
          onTap: () => _showRegionDetails(context, units, region, size),
        ),
      ),
    );
  }

  void _showRegionDetails(
    BuildContext context,
    UnitFormatter units,
    CachedRegion region,
    String size,
  ) {
    final theme = Theme.of(context);

    showModalBottomSheet(
      context: context,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(region.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            _buildDetailRow(context, context.l10n.maps_offline_size, size),
            _buildDetailRow(
              context,
              context.l10n.maps_offline_tiles,
              region.tileCount.toString(),
            ),
            _buildDetailRow(
              context,
              context.l10n.maps_offline_zoomRange,
              '${region.minZoom} - ${region.maxZoom}',
            ),
            _buildDetailRow(
              context,
              context.l10n.maps_offline_created,
              _formatDate(region.createdAt),
            ),
            _buildDetailRow(
              context,
              context.l10n.maps_offline_lastAccessed,
              _formatDate(region.lastAccessedAt),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.maps_offline_bounds,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'SW: ${units.formatCoordinates(region.minLat, region.minLng)}\n'
              'NE: ${units.formatCoordinates(region.maxLat, region.maxLng)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // Shown to the diver, so it follows Manage - Units rather than a fixed
  // ISO stamp (#1512).
  String _formatDate(DateTime date) =>
      ref.watch(unitFormatterProvider).formatDate(date);

  Future<void> _confirmDeleteRegion(
    BuildContext context,
    CachedRegion region,
    Set<String>? regionStoreIds,
  ) async {
    // The same answer the list is already showing, rather than a fresh read.
    // Awaiting the tile cache here would leave the button doing nothing
    // visible for as long as the backend took, and it would let the dialog
    // contradict the size printed on the row behind it.
    //
    // Null means the answer has not arrived yet, which is not proof that the
    // region owns its tiles: falling back to the message that promises
    // nothing is the direction that cannot mislead. It under-promises for the
    // moment or two before the store list resolves, and never the reverse.
    final ownsTiles = regionStoreIds?.contains(region.id) ?? false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.maps_offline_deleteRegionTitle),
        content: Text(
          ownsTiles
              ? context.l10n.maps_offline_deleteRegionMessage(
                  region.name,
                  region.tileCount,
                  region.formattedSize,
                )
              : context.l10n.maps_offline_deleteRegionLegacyMessage(
                  region.name,
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(context.l10n.common_action_delete),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref
        .read(cachedRegionsNotifierProvider.notifier)
        .deleteRegion(region.id);

    // A delete that could not remove the tiles leaves the region in the list
    // on purpose, so that the bytes stay reachable. Without a message that
    // reads as the delete button simply not working.
    final error = ref.read(cachedRegionsNotifierProvider).error;
    if (error == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.maps_offline_error('$error'))),
    );
  }

  Future<void> _showClearCacheDialog(BuildContext context) async {
    final cacheStats = ref.read(cacheStatsProvider);

    final statsText = cacheStats.whenOrNull(
      data: (stats) => context.l10n.maps_offline_clearCacheStats(
        stats.tileCount,
        stats.formattedSize,
      ),
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.maps_offline_clearAllCacheTitle),
        content: Text(
          '${context.l10n.maps_offline_clearAllCacheMessage}\n\n'
          '${statsText ?? ""}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(context.l10n.maps_offline_clearAll),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(cachedRegionsNotifierProvider.notifier).clearAllCache();

      // The clear goes region by region, so a locked store leaves that region
      // behind while the rest go. Without a message that reads as "Clear all"
      // quietly declining to clear all.
      final error = ref.read(cachedRegionsNotifierProvider).error;
      if (error == null || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.maps_offline_error('$error'))),
      );
    }
  }
}
