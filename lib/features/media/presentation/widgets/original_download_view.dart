import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/widgets/toolbar_progress_ring.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The viewer's loading state for a shared album's video whose original may
/// have to download whole before it plays (issue #6158): how far that has
/// got, and a way out of it. Only a spinner while nothing downloads.
class OriginalDownloadView extends ConsumerWidget {
  const OriginalDownloadView({
    super.key,
    required this.url,
    required this.onPlaySmaller,
  });

  /// The original's address.
  final Uri url;

  /// The diver would rather watch the smaller copy now.
  final VoidCallback onPlaySmaller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cache = ref.watch(networkVideoCacheProvider);
    final l10n = context.l10n;
    return StreamBuilder<void>(
      stream: cache.changes,
      builder: (context, _) {
        if (!cache.isDownloading(url)) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white54),
          );
        }
        final progress = cache.progressOf(url);
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(
                  value: progress,
                  color: MediaOverlayColors.labelText,
                ),
                const SizedBox(height: Spacing.s16),
                Text(
                  progress == null
                      ? l10n.media_quality_downloading
                      : l10n.media_quality_downloadingPercent(
                          scanPercentText(context, progress),
                        ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: MediaOverlayColors.labelText,
                  ),
                ),
                const SizedBox(height: Spacing.s16),
                FilledButton.tonal(
                  key: const Key('videoPlaySmaller'),
                  onPressed: onPlaySmaller,
                  child: Text(l10n.media_quality_playSmaller),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
