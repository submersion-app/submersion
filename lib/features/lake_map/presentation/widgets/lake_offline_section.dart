import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_country_list.dart';
import 'package:submersion/features/maps/presentation/widgets/offline_maps_section_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/byte_format.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The Offline Maps page's section for the 3D lake map (issue #5327): the
/// tiles cached while viewing lakes, and the lakes of the lake pack, by country
/// and searchable, to download for use without a connection.
///
/// A sliver, for a [CustomScrollView]: the pack has about two thousand lakes,
/// and only the rows on screen are built.
class LakeOfflineSection extends ConsumerWidget {
  const LakeOfflineSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The pack's lakes, or without coverage the ones downloaded here.
    final manifest = ref.watch(lakeOfflineListProvider);
    final usage = ref.watch(lakeStorageUsageProvider).value;
    final waters = manifest.value?.waters ?? const <LakeWater>[];
    return SliverMainAxisGroup(
      key: const ValueKey('lakeOfflineSection'),
      slivers: [
        SliverToBoxAdapter(child: _head(context, ref, usage)),
        if (manifest.isLoading && !manifest.hasValue)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(Spacing.s16),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (manifest.hasError && !manifest.hasValue)
          SliverToBoxAdapter(
            child: ListTile(
              title: Text(l10n.lakeMap_error_load),
              subtitle: TileSubtitleAction(
                label: l10n.common_action_retry,
                onPressed: () => retryLakePackManifest(ref),
              ),
            ),
          )
        else if (waters.isEmpty)
          SliverToBoxAdapter(
            child: ListTile(title: Text(l10n.lakeMap_error_noPack)),
          )
        else
          LakeOfflineCountryList(waters: waters),
      ],
    );
  }

  /// The heading, the viewing cache and what the list below is for.
  Widget _head(BuildContext context, WidgetRef ref, LakeStorageUsage? usage) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfflineMapsSectionHeader(l10n.lakeMap_offline_section),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: ListTile(
            leading: const Icon(Icons.layers_clear_outlined),
            title: Text(l10n.lakeMap_offline_cache_title),
            subtitle: Text(
              l10n.lakeMap_offline_cache_subtitle(
                formatBytes(usage?.cacheBytes ?? 0),
              ),
            ),
            trailing: IconButton(
              key: const ValueKey('lakeOfflineClearCache'),
              icon: const Icon(Icons.delete_outline),
              tooltip: l10n.lakeMap_offline_cache_clear,
              onPressed: (usage?.cacheBytes ?? 0) == 0
                  ? null
                  : () => _clearCache(context, ref),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s16,
            Spacing.s16,
            Spacing.s8,
          ),
          child: Text(
            l10n.lakeMap_offline_hint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Future<void> _clearCache(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = context.l10n.lakeMap_offline_cache_cleared;
    final failed = context.l10n.lakeMap_offline_cache_clearFailed;
    final ok = await ref.read(lakeDownloadsProvider.notifier).clearCache();
    messenger.showSnackBar(SnackBar(content: Text(ok ? done : failed)));
  }
}
