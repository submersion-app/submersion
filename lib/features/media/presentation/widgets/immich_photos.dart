import 'package:flutter/material.dart';

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The size of one thumbnail in the trip row.
const double _tileSize = 96;

/// How many rows of thumbnails the trip row shows before "+N".
const int _maxRows = 2;

typedef ImmichMedia = ProviderListenable<AsyncValue<List<MediaItem>?>>;

/// A trip's Immich photos, shown live from the server and never stored, in
/// at most two rows; the last tile opens the rest in the viewer.
class ImmichPhotos extends ConsumerWidget {
  const ImmichPhotos({super.key, required this.photos});

  final ImmichMedia photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(photos).value ?? const <MediaItem>[];
    final settings = ref.watch(unitFormatterProvider).settings;
    void open(int index) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            MediaViewerPage(mediaList: items, initialMediaId: items[index].id),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (items.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) {
              final perRow =
                  ((constraints.maxWidth + Spacing.s4) /
                          (_tileSize + Spacing.s4))
                      .floor()
                      .clamp(1, 1000);
              final capacity = perRow * _maxRows;
              final overflow = items.length > capacity;
              final shown = overflow ? capacity - 1 : items.length;
              return Padding(
                padding: const EdgeInsets.only(top: Spacing.s8),
                child: Wrap(
                  spacing: Spacing.s4,
                  runSpacing: Spacing.s4,
                  children: [
                    for (var i = 0; i < shown; i++)
                      _Tile(
                        onTap: () => open(i),
                        child: MediaThumbnailTile(
                          item: items[i],
                          settings: settings,
                          isSelectionMode: false,
                          isSelected: false,
                          semanticsLabel: context.l10n.media_immich_tileTooltip,
                          targetSize: const Size.square(_tileSize),
                        ),
                      ),
                    if (overflow)
                      _Tile(
                        onTap: () => open(shown),
                        child: ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: Center(
                            child: Text(
                              context.l10n.media_immich_more(
                                items.length - shown,
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ImmichLoadState(photos: photos),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _tileSize,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: child,
      ),
    ),
  );
}

/// A thin progress bar while [photos] first loads and the reason when it
/// fails; the photos themselves show elsewhere.
class ImmichLoadState extends ConsumerWidget {
  const ImmichLoadState({super.key, required this.photos});

  final ImmichMedia photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(photos)) {
      AsyncError(:final error) => Padding(
        padding: const EdgeInsets.only(top: Spacing.s8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 16),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                context.l10n.media_immich_failed(
                  immichErrorText(context.l10n, error),
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
      AsyncLoading(hasValue: false) => const Padding(
        padding: EdgeInsets.only(top: Spacing.s8),
        child: LinearProgressIndicator(),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

/// [error] from the Immich client in the user's words.
String immichErrorText(AppLocalizations l10n, Object error) => switch (error) {
  ImmichException(error: ImmichError.unreachable) =>
    l10n.media_immich_error_unreachable,
  ImmichException(error: ImmichError.keyRejected) =>
    l10n.media_immich_error_keyRejected,
  ImmichException(error: ImmichError.tooOld) => l10n.media_immich_error_tooOld,
  ImmichException(error: ImmichError.status, :final statusCode?) =>
    l10n.media_immich_error_status(statusCode),
  _ => l10n.media_immich_error_badAnswer,
};
