import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/maps/presentation/widgets/offline_maps_section_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/byte_format.dart';
import 'package:submersion/shared/widgets/sliver_card.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The Offline Maps page's section for the 3D lake map (issue #5327): the
/// tiles cached while viewing lakes, and each lake of the lake pack to
/// download for use without a connection.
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
    final waters = [...?manifest.value?.waters]
      ..sort((a, b) => compareTextForSort(a.name, b.name));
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
          SliverCard(
            margin: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            sliver: SliverList.separated(
              itemCount: waters.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => _LakeTile(water: waters[i]),
            ),
          ),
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

class _LakeTile extends ConsumerWidget {
  const _LakeTile({required this.water});

  final LakeWater water;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final progress = ref.watch(
      lakeDownloadsProvider.select((s) => s[water.id]),
    );
    final offline = ref.watch(lakeOfflineLakesProvider).value?[water.id];
    final partial = ref.watch(lakePartialDownloadsProvider).value?[water.id];
    final size = formatBytes(water.asset.size);
    final Widget subtitle;
    final Widget trailing;
    if (progress != null) {
      subtitle = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: Spacing.s4),
          LinearProgressIndicator(value: progress.fraction),
          const SizedBox(height: Spacing.s4),
          Text(
            l10n.lakeMap_offline_progress(
              formatBytes(progress.received),
              formatBytes(progress.total),
            ),
          ),
        ],
      );
      trailing = IconButton(
        key: ValueKey('lakeOfflineCancel_${water.id}'),
        icon: const Icon(Icons.close),
        tooltip: l10n.lakeMap_offline_cancel,
        onPressed: () =>
            ref.read(lakeDownloadsProvider.notifier).cancel(water.id),
      );
    } else if (offline == null && partial != null) {
      // A stopped download: resume it, or give its space back.
      subtitle = Text(
        l10n.lakeMap_offline_progress(formatBytes(partial), size),
      );
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('lakeOfflineDownload_${water.id}'),
            icon: const Icon(Icons.download_outlined),
            tooltip: l10n.lakeMap_offline_download,
            onPressed: () => _download(context, ref),
          ),
          IconButton(
            key: ValueKey('lakeOfflineRemove_${water.id}'),
            icon: const Icon(Icons.delete_outline),
            tooltip: l10n.lakeMap_offline_remove,
            onPressed: () => _remove(context, ref),
          ),
        ],
      );
    } else if (offline != null) {
      final outdated = offline == LakeOfflineState.outdated;
      subtitle = Text(
        outdated
            ? l10n.lakeMap_offline_outdated(size)
            : l10n.lakeMap_offline_saved(size),
      );
      final remove = IconButton(
        key: ValueKey('lakeOfflineRemove_${water.id}'),
        icon: const Icon(Icons.delete_outline),
        tooltip: l10n.lakeMap_offline_remove,
        onPressed: () => _remove(context, ref),
      );
      trailing = outdated
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: ValueKey('lakeOfflineUpdate_${water.id}'),
                  icon: const Icon(Icons.update),
                  tooltip: l10n.lakeMap_offline_update,
                  onPressed: () => _download(context, ref),
                ),
                remove,
              ],
            )
          : remove;
    } else {
      subtitle = Text(size);
      trailing = IconButton(
        key: ValueKey('lakeOfflineDownload_${water.id}'),
        icon: const Icon(Icons.download_outlined),
        tooltip: l10n.lakeMap_offline_download,
        onPressed: () => _download(context, ref),
      );
    }
    // Its own Material, for the buttons' ink (see [SliverCard]).
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(
          offline == null ? Icons.water : Icons.offline_pin_outlined,
        ),
        title: Text(water.name),
        subtitle: subtitle,
        trailing: trailing,
      ),
    );
  }

  Future<void> _download(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final failedText = context.l10n.lakeMap_offline_failed(water.name);
    final failure = await ref
        .read(lakeDownloadsProvider.notifier)
        .download(water);
    if (failure == null || failure == LakeDownloadFailure.cancelled) return;
    messenger.showSnackBar(SnackBar(content: Text(failedText)));
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    // Read before the dialog: the row may be gone from the list by its end.
    final downloads = ref.read(lakeDownloadsProvider.notifier);
    final failed = l10n.lakeMap_offline_removeFailed(water.name);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.lakeMap_offline_removeTitle(water.name)),
        content: Text(l10n.lakeMap_offline_removeMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.lakeMap_offline_remove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final removed = await downloads.remove(water);
    if (!removed) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}
