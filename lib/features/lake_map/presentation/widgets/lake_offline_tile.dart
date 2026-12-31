import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/byte_format.dart';

/// One lake with its offline copy: its size or download state, and the
/// buttons to download, stop, resume, update or remove it. The Offline
/// Maps page lists lakes with it, and so does the site catalogue browser,
/// where a tap on the row opens the lake.
class LakeOfflineTile extends ConsumerWidget {
  const LakeOfflineTile({
    super.key,
    required this.water,
    this.onTap,
    this.note,
    this.knownOnly = false,
  });

  final LakeWater water;

  /// The row's own tap, apart from its buttons; none by default.
  final VoidCallback? onTap;

  /// A line above the size or state, such as how many of the diver's
  /// sites lie in the lake.
  final String? note;

  /// Whether the row reads what is on the device against the coverage the
  /// device already knows, and so starts no check of the published lake
  /// pack: for a row in a list the diver did not open to see lakes (a
  /// search of the whole site catalogue). Its buttons act as everywhere,
  /// and a download or a removal still checks.
  final bool knownOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final progress = ref.watch(
      lakeDownloadsProvider.select((s) => s[water.id]),
    );
    final offline = ref
        .watch(
          knownOnly ? lakeKnownOfflineLakesProvider : lakeOfflineLakesProvider,
        )
        .value?[water.id];
    final partial = ref
        .watch(
          knownOnly
              ? lakeKnownPartialDownloadsProvider
              : lakePartialDownloadsProvider,
        )
        .value?[water.id];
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
        contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
        leading: Icon(
          offline == null ? Icons.water : Icons.offline_pin_outlined,
        ),
        title: Text(water.name),
        subtitle: note == null
            ? subtitle
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [Text(note!), subtitle],
              ),
        trailing: trailing,
        onTap: onTap,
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
