import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/features/maps/presentation/widgets/offline_maps_section_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/byte_format.dart';
import 'package:submersion/shared/widgets/sliver_card.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The Offline Maps page's section for the lake map (issue #5327): the
/// tiles cached while viewing lakes, and the lakes on this device, kept for
/// use without a connection or part way there.
///
/// Lakes are found and downloaded in the site catalogue browser, which the
/// section's last row opens (issue #6219): this page is where their space
/// is seen and given back.
///
/// A sliver, for a [CustomScrollView]: only the rows on screen are built.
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
        else ...[
          _LakesOnDevice(waters: waters),
          SliverToBoxAdapter(child: _findLakes(context)),
        ],
      ],
    );
  }

  /// The way to every lake: the site catalogue browser's lakes section.
  Widget _findLakes(BuildContext context) => Card(
    margin: const EdgeInsets.fromLTRB(
      Spacing.s16,
      Spacing.s8,
      Spacing.s16,
      Spacing.s8,
    ),
    child: ListTile(
      key: const ValueKey('lakeOfflineFind'),
      leading: const Icon(Icons.add),
      title: Text(context.l10n.lakeMap_offline_find),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/sites/catalogue?section=lakes'),
    ),
  );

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

/// The lakes of [waters] that are on this device, by name: kept offline
/// (current or an older copy), downloading, or stopped part way. Nothing
/// when there are none.
class _LakesOnDevice extends ConsumerStatefulWidget {
  const _LakesOnDevice({required this.waters});

  final List<LakeWater> waters;

  @override
  ConsumerState<_LakesOnDevice> createState() => _LakesOnDeviceState();
}

class _LakesOnDeviceState extends ConsumerState<_LakesOnDevice> {
  /// The lakes listed when both reads of what is on the device had last
  /// answered.
  Set<String> _listed = const {};

  @override
  Widget build(BuildContext context) {
    final offlineRead = ref.watch(lakeOfflineLakesProvider);
    final partialRead = ref.watch(lakePartialDownloadsProvider);
    final offline = offlineRead.value ?? const {};
    final partial = partialRead.value ?? const {};
    // Only which lakes are downloading, as one text, so a download's
    // progress rebuilds its own row and not the list.
    final running = ref
        .watch(
          lakeDownloadsProvider.select(
            (running) => (running.keys.toList()..sort()).join('\n'),
          ),
        )
        .split('\n')
        .toSet();
    // When a download ends it is no longer running, and the two reads are
    // made again, apart: one can drop the lake before the other gains it.
    // Until both have answered, a lake that was listed stays.
    final settling = offlineRead.isLoading || partialRead.isLoading;
    bool isHere(String id) =>
        offline.containsKey(id) ||
        partial.containsKey(id) ||
        running.contains(id) ||
        (settling && _listed.contains(id));
    final here = [
      for (final water in widget.waters)
        if (isHere(water.id)) water,
    ]..sort((a, b) => compareTextForSort(a.name, b.name));
    if (!settling) _listed = {for (final water in here) water.id};
    if (here.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverCard(
      margin: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      sliver: SliverList.separated(
        itemCount: here.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) => LakeOfflineTile(
          key: ValueKey('lakeOffline_${here[index].id}'),
          water: here[index],
        ),
      ),
    );
  }
}
