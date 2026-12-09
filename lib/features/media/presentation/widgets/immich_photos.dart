import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/presentation/pages/immich_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The size of one thumbnail.
const double _tileSize = 96;

/// The Immich photos [photos] finds, shown live from the server and never
/// stored, below the stored photos of a Photos & videos card. Shows nothing
/// while Immich is not set up on this device or finds no photos.
class ImmichPhotos extends ConsumerWidget {
  const ImmichPhotos({super.key, required this.photos});

  final ProviderListenable<AsyncValue<List<ImmichAsset>?>> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(immichApiProvider);
    if (api == null) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final Widget? body = switch (ref.watch(photos)) {
      AsyncData(:final value?) when value.isNotEmpty => Wrap(
        spacing: Spacing.s4,
        runSpacing: Spacing.s4,
        children: [
          for (var i = 0; i < value.length; i++)
            _Tile(
              api: api,
              asset: value[i],
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ImmichViewerPage(
                    api: api,
                    assets: value,
                    initialIndex: i,
                  ),
                ),
              ),
            ),
        ],
      ),
      AsyncData() => null,
      AsyncError(:final error) => Row(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 16),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              context.l10n.media_immich_failed('$error'),
              style: textTheme.bodySmall,
            ),
          ),
        ],
      ),
      _ => const LinearProgressIndicator(),
    };
    if (body == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: body,
    );
  }
}

/// A thin progress bar while [photos] loads and the reason when it fails;
/// the photos themselves show in the media grid.
class ImmichLoadState extends ConsumerWidget {
  const ImmichLoadState({super.key, required this.photos});

  final ProviderListenable<AsyncValue<List<ImmichAsset>?>> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(immichApiProvider) == null) return const SizedBox.shrink();
    return switch (ref.watch(photos)) {
      AsyncError(:final error) => Padding(
        padding: const EdgeInsets.only(top: Spacing.s8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 16),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                context.l10n.media_immich_failed('$error'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
      AsyncLoading() => const Padding(
        padding: EdgeInsets.only(top: Spacing.s8),
        child: LinearProgressIndicator(),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.api, required this.asset, required this.onTap});

  final ImmichApi api;
  final ImmichAsset asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final decodeSize = (_tileSize * MediaQuery.devicePixelRatioOf(context))
        .round();
    return Tooltip(
      message: context.l10n.media_immich_tileTooltip,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.r8),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              CachedNetworkImage(
                imageUrl: api.thumbnailUrl(asset.id),
                httpHeaders: api.headers,
                width: _tileSize,
                height: _tileSize,
                memCacheWidth: decodeSize,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    ColoredBox(color: scheme.surfaceContainerHighest),
                errorWidget: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image_outlined),
                ),
              ),
              // Marks the photo as one shown from Immich, not stored here.
              Positioned(
                left: Spacing.s4,
                top: Spacing.s4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.s2),
                    child: Icon(
                      Icons.image_outlined,
                      size: 14,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (asset.isVideo)
                Positioned(
                  right: Spacing.s4,
                  bottom: Spacing.s4,
                  child: Icon(Icons.play_circle_outline, color: scheme.surface),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
