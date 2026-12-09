import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/presentation/pages/immich_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The size of one thumbnail in the strip.
const double _tileSize = 96;

/// A row of the Immich photos [photos] finds, shown live from the server and
/// never stored. Shows nothing while Immich is not set up on this device.
class ImmichPhotoStrip extends ConsumerWidget {
  const ImmichPhotoStrip({super.key, required this.photos});

  final ProviderListenable<AsyncValue<List<ImmichAsset>?>> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(immichApiProvider);
    final async = ref.watch(photos);
    if (api == null) return const SizedBox.shrink();
    if (async case AsyncData(value: null)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final Widget body = switch (async) {
      AsyncData(:final value?) when value.isNotEmpty => SizedBox(
        height: _tileSize,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: value.length,
          separatorBuilder: (_, _) => const SizedBox(width: Spacing.s4),
          itemBuilder: (context, i) => _Tile(
            api: api,
            asset: value[i],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ImmichViewerPage(api: api, assets: value, initialIndex: i),
              ),
            ),
          ),
        ),
      ),
      AsyncData() => Text(l10n.media_immich_none, style: textTheme.bodySmall),
      AsyncError(:final error) => Row(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 16),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              l10n.media_immich_failed('$error'),
              style: textTheme.bodySmall,
            ),
          ),
        ],
      ),
      _ => const LinearProgressIndicator(),
    };
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(switch (async) {
                AsyncData(:final value?) when value.isNotEmpty =>
                  l10n.media_immich_stripTitleCount(value.length),
                _ => l10n.media_immich_stripTitle,
              }, style: textTheme.titleMedium),
              const SizedBox(height: Spacing.s12),
              body,
            ],
          ),
        ),
      ),
    );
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r8),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            CachedNetworkImage(
              imageUrl: api.thumbnailUrl(asset.id),
              httpHeaders: api.headers,
              width: _tileSize,
              height: _tileSize,
              fit: BoxFit.cover,
              placeholder: (_, _) =>
                  ColoredBox(color: scheme.surfaceContainerHighest),
              errorWidget: (_, _, _) => ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: const Icon(Icons.broken_image_outlined),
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
    );
  }
}
