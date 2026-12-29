import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/widgets/toolbar_progress_ring.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/keeps_screen_on.dart';

/// The viewer's loading state for a video that may play its original (issue
/// #6158). A shared album's downloads whole first: how far that has got, and
/// a way out of it, with only a spinner while nothing downloads. One that
/// streams has no progress to show; the way out comes once it has taken
/// [offerAfter] to start.
class OriginalDownloadView extends ConsumerWidget {
  const OriginalDownloadView({
    super.key,
    required this.url,
    required this.onPlaySmaller,
  });

  /// How long an original may take to start before the way out is offered.
  static const offerAfter = Duration(seconds: 2);

  /// Where the original downloads from; null for one that streams.
  final Uri? url;

  /// The diver would rather watch the smaller copy now.
  final VoidCallback onPlaySmaller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = this.url;
    if (url == null) return _SlowStart(onPlaySmaller: onPlaySmaller);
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
        // A phone that locks suspends the app, and the download with it.
        return KeepsScreenOn(
          child: Center(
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
                  _PlaySmallerButton(onPressed: onPlaySmaller),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A spinner, joined by the way out once the video has taken
/// [OriginalDownloadView.offerAfter] to start: most start sooner, and a
/// button that came and went would only flicker.
class _SlowStart extends StatefulWidget {
  const _SlowStart({required this.onPlaySmaller});

  final VoidCallback onPlaySmaller;

  @override
  State<_SlowStart> createState() => _SlowStartState();
}

class _SlowStartState extends State<_SlowStart> {
  late final Timer _wait;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _wait = Timer(
      OriginalDownloadView.offerAfter,
      () => setState(() => _slow = true),
    );
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(color: MediaOverlayColors.labelText),
        if (_slow) ...[
          const SizedBox(height: Spacing.s24),
          _PlaySmallerButton(onPressed: widget.onPlaySmaller),
        ],
      ],
    ),
  );
}

class _PlaySmallerButton extends StatelessWidget {
  const _PlaySmallerButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.tonal(
    key: const Key('videoPlaySmaller'),
    onPressed: onPressed,
    child: Text(context.l10n.media_quality_playSmaller),
  );
}
