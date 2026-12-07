import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/offline_copies_summary_loader.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/photos_copies_provider.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_dialogs.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_failures_sheet.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_limit_tile.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Offline on this device (issue #5443): keep every store-backed video, and
/// every photo, on this device so they open with no connection.
class OfflineCopiesPage extends ConsumerWidget {
  const OfflineCopiesPage({super.key});

  /// More items than this left to download shows the keep-open hint: a short
  /// backlog finishes in one sitting anyway.
  static const _backlogHint = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(offlineCopiesSettingsProvider);
    final summary = ref.watch(offlineCopiesSummaryProvider).value;
    final status =
        ref.watch(offlineCopiesStatusProvider).value ??
        const OfflineCopiesStatus();
    final storeLabel = ref.watch(photosCopiesProvider).value?.label;
    final store = storeLabel ?? l10n.settings_offline_theCloud;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_offline_title)),
      body: settings == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: Spacing.s24),
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.videocam_outlined),
                  title: Text(l10n.settings_offline_keepVideos),
                  subtitle: _keptLine(
                    context,
                    summary?.videosKept,
                    summary?.videosWanted,
                    summary?.videoBytes,
                  ),
                  value: settings.videos,
                  onChanged: (on) =>
                      _setType(context, ref, MediaType.video, on, store),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.photo_outlined),
                  title: Text(l10n.settings_offline_keepPhotos),
                  subtitle: _keptLine(
                    context,
                    summary?.photosKept,
                    summary?.photosWanted,
                    summary?.photoBytes,
                  ),
                  value: settings.photos,
                  onChanged: (on) =>
                      _setType(context, ref, MediaType.photo, on, store),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.signal_cellular_alt),
                  title: Text(l10n.settings_offline_useMobileData),
                  subtitle: settings.cellular
                      ? null
                      : Text(l10n.settings_offline_waitsForWifi),
                  value: settings.cellular,
                  onChanged: (on) => ref
                      .read(offlineCopiesSettingsProvider.notifier)
                      .setCellular(on),
                ),
                OfflineCopiesLimitTile(store: store),
                if (settings.videos || settings.photos) ...[
                  _StatusTile(
                    status: status,
                    store: storeLabel,
                    formatDate: ref.watch(unitFormatterProvider).formatDate,
                  ),
                  if (_remaining(settings, summary, status) > _backlogHint)
                    ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: Text(
                        l10n.settings_offline_keepOpen,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
                if (summary != null && summary.failures.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.error_outline),
                    title: Text(
                      l10n.settings_offline_failures(summary.failures.length),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showOfflineCopiesFailures(context),
                  ),
                if (summary != null && summary.keptCount > 0)
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: Text(l10n.settings_offline_remove),
                    onTap: () => _removeAll(context, ref, summary, store),
                  ),
              ],
            ),
    );
  }

  /// Items still to download: what is wanted and not kept, less what the
  /// storage limit leaves to the store.
  static int _remaining(
    OfflineCopiesSettings settings,
    OfflineCopiesSummary? summary,
    OfflineCopiesStatus status,
  ) {
    if (summary == null) return 0;
    var left = 0;
    if (settings.videos) left += summary.videosWanted - summary.videosKept;
    if (settings.photos) left += summary.photosWanted - summary.photosKept;
    return left - status.outsideLimit;
  }

  static Widget? _keptLine(
    BuildContext context,
    int? kept,
    int? wanted,
    int? bytes,
  ) {
    if (kept == null || wanted == null || bytes == null) return null;
    final l10n = context.l10n;
    if (kept == 0 && wanted == 0) {
      return Text(l10n.settings_offline_nothingYet);
    }
    return Text(
      kept >= wanted
          ? l10n.settings_offline_allKept(kept, formatBytes(bytes))
          : l10n.settings_offline_keptLine(kept, wanted, formatBytes(bytes)),
    );
  }

  /// Turning a switch on keeps that type from now on. Turning it off asks
  /// first when copies are kept, then removes them; cancelling leaves the
  /// switch on.
  static Future<void> _setType(
    BuildContext context,
    WidgetRef ref,
    MediaType type,
    bool on,
    String store,
  ) async {
    // Read before any await: the page may be left while a dialog or a
    // write is pending, and a disposed widget's ref cannot be read.
    final notifier = ref.read(offlineCopiesSettingsProvider.notifier);
    final keeperFuture = ref.read(offlineCopiesKeeperProvider.future);
    final summaryFuture = ref.read(offlineCopiesSummaryProvider.future);
    final isVideo = type == MediaType.video;
    if (on) {
      await (isVideo ? notifier.setVideos(true) : notifier.setPhotos(true));
      return;
    }
    // Waits for the counts, so a switch turned off as the page opens still
    // asks before removing anything.
    OfflineCopiesSummary? summary;
    try {
      summary =
          ref.read(offlineCopiesSummaryProvider).value ?? await summaryFuture;
    } on Object {
      summary = null;
    }
    if (!context.mounted) return;
    // Every copy the removal takes, not only those the counts show.
    final removed = summary?.removedWith(type);
    final count = removed?.count;
    final bytes = removed?.bytes;
    if (count != null && count > 0) {
      final l10n = context.l10n;
      final confirmed = await confirmRemoveOfflineCopies(
        context,
        title: isVideo
            ? l10n.settings_offline_offVideosTitle
            : l10n.settings_offline_offPhotosTitle,
        count: count,
        bytes: bytes ?? 0,
        store: store,
      );
      if (!confirmed) return;
    }
    await (isVideo ? notifier.setVideos(false) : notifier.setPhotos(false));
    final keeper = await keeperFuture;
    await keeper?.removeType(type);
  }

  static Future<void> _removeAll(
    BuildContext context,
    WidgetRef ref,
    OfflineCopiesSummary summary,
    String store,
  ) async {
    final notifier = ref.read(offlineCopiesSettingsProvider.notifier);
    final keeperFuture = ref.read(offlineCopiesKeeperProvider.future);
    final confirmed = await confirmRemoveOfflineCopies(
      context,
      title: context.l10n.settings_offline_removeConfirmTitle,
      count: summary.keptCount,
      bytes: summary.totalBytes,
      store: store,
    );
    if (!confirmed) return;
    await notifier.setVideos(false);
    await notifier.setPhotos(false);
    final keeper = await keeperFuture;
    await keeper?.removeAll();
  }
}

/// What the keeper is doing, or what holds it back: always an icon and a
/// sentence, never colour alone.
class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.status,
    required this.store,
    required this.formatDate,
  });

  final OfflineCopiesStatus status;

  /// The store's name, or null when it is not known here.
  final String? store;

  /// The diver's date format, for how far back the storage limit keeps.
  final String Function(DateTime) formatDate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = status.currentName;
    if (status.running && name != null) {
      final done = status.currentBytes ?? 0;
      final total = status.currentTotal;
      return ListTile(
        leading: const Icon(Icons.downloading),
        title: Text(
          total == null
              ? l10n.settings_offline_downloadingName(name)
              : l10n.settings_offline_downloading(
                  name,
                  formatBytes(done),
                  formatBytes(total),
                ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: Spacing.s8),
          child: LinearProgressIndicator(
            value: total == null || total == 0 ? null : done / total,
          ),
        ),
      );
    }
    final (icon, text) = switch (status.hold) {
      KeeperHold.waitingForWifi => (
        Icons.wifi_off,
        l10n.settings_offline_holdWaitingForWifi,
      ),
      KeeperHold.offline => (
        Icons.cloud_off_outlined,
        l10n.settings_offline_holdOffline,
      ),
      KeeperHold.lowStorage => (
        Icons.sd_storage_outlined,
        l10n.settings_offline_holdLowStorage(
          formatBytes(status.freeBytes ?? 0),
        ),
      ),
      KeeperHold.noStore => (
        Icons.link_off,
        switch (store) {
          final name? => l10n.settings_offline_holdNoStore(name),
          null => l10n.settings_offline_holdNoStoreGeneric,
        },
      ),
      KeeperHold.off || KeeperHold.none => _limitLine(context),
    };
    if (icon == null || text == null) return const SizedBox.shrink();
    return ListTile(leading: Icon(icon), title: Text(text));
  }

  /// The storage limit's line, when it stopped the keeper short of the
  /// library: how far back copies go, and that older ones stream.
  (IconData?, String?) _limitLine(BuildContext context) {
    final l10n = context.l10n;
    final name = store ?? l10n.settings_offline_theCloud;
    final backTo = status.keptBackTo;
    final parts = [
      if (status.limitReached && backTo != null)
        l10n.settings_offline_limitReached(formatDate(backTo), name),
      if (status.tooLarge > 0)
        l10n.settings_offline_limitTooLarge(status.tooLarge, name),
    ];
    if (parts.isEmpty) return (null, null);
    return (Icons.data_usage, parts.join(' '));
  }
}
