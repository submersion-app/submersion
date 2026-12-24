import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/media/data/media_cache_settings.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_settings_provider.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_usage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// A cache size as the sliders show it: whole megabytes below a gigabyte,
/// whole gigabytes from there. Every stop is one or the other.
///
/// The suffixes are not localized, as nowhere else in the app (see
/// `formatBytes`), and a byte is not one of the diver's unit settings.
String formatMediaCacheSize(int mb) =>
    mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';

/// The two media cache sizes (issue #3337): decoded images in memory, and
/// thumbnails on disk. Each is a slider over fixed stops, with what its
/// cache holds now (issue #6008).
class MediaCacheSettingsCard extends ConsumerStatefulWidget {
  const MediaCacheSettingsCard({super.key});

  @override
  ConsumerState<MediaCacheSettingsCard> createState() =>
      _MediaCacheSettingsCardState();
}

class _MediaCacheSettingsCardState
    extends ConsumerState<MediaCacheSettingsCard> {
  /// True while an Empty cache runs: a second tap would race the first
  /// over the same files (#6008).
  bool _emptying = false;

  @override
  void initState() {
    super.initState();
    // The thumbnail figure is shared with Storage usage, which keeps it for
    // the session: ask for a fresh one on every visit, so a size measured
    // before the diver browsed photos is not shown here (#6008). After the
    // first frame: invalidating a figure already held schedules a rebuild,
    // which must not happen while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.invalidate(
        storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs),
      );
    });
  }

  Future<void> _empty(MediaCacheSettingsNotifier notifier) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _emptying = true);
    final EmptyDiskCacheResult result;
    try {
      result = await notifier.emptyDiskCache();
    } finally {
      if (mounted) setState(() => _emptying = false);
    }
    if (!mounted) return;
    if (result.status != EmptyDiskCacheStatus.failed) {
      ref.read(thumbnailFilesLeftOverNotifierProvider.notifier).state =
          result.status == EmptyDiskCacheStatus.partlyEmptied;
      // Emptying clears the decoded images in memory as well.
      refreshThumbnailCacheUsage(ref);
      ref.invalidate(imageCacheUsageProvider);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(switch (result) {
            EmptyDiskCacheResult(status: EmptyDiskCacheStatus.failed) =>
              l10n.settings_mediaCache_disk_emptyFailed,
            // A file held open elsewhere survived: say so rather than
            // report success (#6008).
            EmptyDiskCacheResult(status: EmptyDiskCacheStatus.partlyEmptied) =>
              l10n.settings_mediaCache_disk_partlyEmptied,
            // What the clear itself freed, never a figure from the last
            // render: a second tap finds nothing and names no amount.
            EmptyDiskCacheResult(:final freedBytes) when freedBytes > 0 =>
              l10n.settings_mediaCache_disk_emptiedFreed(
                formatBytes(freedBytes),
              ),
            _ => l10n.settings_mediaCache_disk_emptied,
          }),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.watch(mediaCacheSettingsProvider);
    final notifier = ref.read(mediaCacheSettingsProvider.notifier);
    // What each cache holds now, beside the size it may grow to (#6008).
    final memoryUsed = ref.watch(imageCacheUsageProvider);
    final diskUsed = ref.watch(thumbnailCacheUsageProvider).value;
    final leftOver = ref.watch(thumbnailFilesLeftOverNotifierProvider);

    // The same style as Test Connection on the network settings page.
    Widget emptyButton({Key? key, VoidCallback? onPressed}) =>
        OutlinedButton.icon(
          key: key,
          onPressed: onPressed,
          icon: const Icon(Icons.delete_sweep_outlined),
          label: Text(l10n.settings_mediaCache_disk_empty),
        );

    return Card(
      child: Column(
        children: [
          _CacheSizeSlider(
            sliderKey: const ValueKey('media_memory_cache_slider'),
            icon: Icons.memory_outlined,
            title: l10n.settings_mediaCache_memory_title,
            subtitle: l10n.settings_mediaCache_memory_subtitle,
            usage: l10n.settings_mediaCache_inUse(formatBytes(memoryUsed)),
            usageKey: const ValueKey('media_memory_cache_usage'),
            steps: kMemoryCacheStepsMb,
            valueMb: settings.memoryCacheMb,
            onChanged: (mb) async {
              await notifier.setMemoryCacheMb(mb);
              // A smaller size evicts down to it at once.
              if (mounted) ref.invalidate(imageCacheUsageProvider);
            },
            // Nothing to empty here, but the two sliders should be the same
            // width. An unseen copy of the disk row's button holds exactly
            // its space, whatever the label's length in this language.
            trailing: ExcludeSemantics(
              child: Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: emptyButton(),
              ),
            ),
          ),
          const Divider(height: 1),
          _CacheSizeSlider(
            sliderKey: const ValueKey('media_disk_cache_slider'),
            icon: Icons.sd_storage_outlined,
            title: l10n.settings_mediaCache_disk_title,
            subtitle: l10n.settings_mediaCache_disk_subtitle,
            // Left out until measured, and where it cannot be. Files a
            // partial empty left behind are on disk but no longer indexed,
            // so the figure says it does not count them (#6008).
            usage: switch (diskUsed) {
              null => null,
              final bytes when leftOver =>
                l10n.settings_mediaCache_inUseLeftover(formatBytes(bytes)),
              final bytes => l10n.settings_mediaCache_inUse(formatBytes(bytes)),
            },
            usageKey: const ValueKey('media_disk_cache_usage'),
            steps: kDiskCacheStepsMb,
            valueMb: settings.diskCacheMb,
            onChanged: (mb) async {
              await notifier.setDiskCacheMb(mb);
              // A smaller size trims the pool at once.
              if (mounted) refreshThumbnailCacheUsage(ref);
            },
            trailing: emptyButton(
              key: const ValueKey('media_disk_cache_empty_button'),
              onPressed: _emptying ? null : () => _empty(notifier),
            ),
          ),
        ],
      ),
    );
  }
}

class _CacheSizeSlider extends StatefulWidget {
  const _CacheSizeSlider({
    required this.sliderKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.steps,
    required this.valueMb,
    required this.onChanged,
    this.usage,
    this.usageKey,
    this.trailing,
  });

  final Key sliderKey;
  final IconData icon;
  final String title;
  final String subtitle;

  /// What the cache holds now, under the subtitle; left out when null.
  final String? usage;
  final Key? usageKey;
  final List<int> steps;
  final int valueMb;
  final Future<void> Function(int mb) onChanged;

  /// Shown to the right of the slider.
  final Widget? trailing;

  @override
  State<_CacheSizeSlider> createState() => _CacheSizeSliderState();
}

class _CacheSizeSliderState extends State<_CacheSizeSlider> {
  /// The stop under the thumb while it is being dragged, null otherwise.
  ///
  /// The size is committed on release only. Every stop passed on the way
  /// would otherwise be stored and, for the disk cache, evicted to at once:
  /// dragging past 256 MB and back would already have deleted the
  /// thumbnails above it.
  int? _draggingMb;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = widget.steps;
    final shownMb = _draggingMb ?? widget.valueMb;
    final size = formatMediaCacheSize(shownMb);
    // The slider runs over stop indices, not megabytes: the stops double,
    // so equal megabytes would crowd the small sizes into one end.
    final index = steps.indexOf(shownMb).clamp(0, steps.length - 1);

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(widget.icon),
            title: Text(widget.title),
            subtitle: switch (widget.usage) {
              null => Text(widget.subtitle),
              final usage => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.subtitle),
                  const SizedBox(height: Spacing.s4),
                  Text(usage, key: widget.usageKey),
                ],
              ),
            },
            trailing: Text(size, style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    key: widget.sliderKey,
                    min: 0,
                    max: (steps.length - 1).toDouble(),
                    divisions: steps.length - 1,
                    value: index.toDouble(),
                    label: size,
                    semanticFormatterCallback: (value) =>
                        formatMediaCacheSize(steps[value.round()]),
                    onChanged: AppHaptics.of(context).slider(
                      (value) =>
                          setState(() => _draggingMb = steps[value.round()]),
                      min: 0,
                      max: (steps.length - 1).toDouble(),
                      stepped: true,
                    ),
                    onChangeEnd: (value) {
                      setState(() => _draggingMb = null);
                      widget.onChanged(steps[value.round()]);
                    },
                  ),
                ),
                if (widget.trailing case final trailing?)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: trailing,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
