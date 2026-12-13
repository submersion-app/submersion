import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/widgets/color_corrected.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/species_id/presentation/widgets/photo_identification_layer.dart';

/// How far the viewer zooms in before an Immich photo's original replaces
/// its preview. Immich's preview is about 1440 px on its long side, which a
/// phone screen at 2x zoom already outgrows.
const double connectorOriginalZoom = 1.25;

/// An Immich photo's original, drawn over its preview once the diver zooms
/// in past [connectorOriginalZoom], so a pinch keeps getting sharper.
///
/// Fetched once per page, and only on a device holding the account's key
/// (the original needs `asset.download`). Until it decodes, or if it cannot
/// (a RAW the platform does not read, a key without the permission), the
/// preview below shows on its own. Drawn at the same fit as the preview, so
/// face boxes and labels placed on the preview stay where they are.
class ConnectorOriginalLayer extends ConsumerStatefulWidget {
  const ConnectorOriginalLayer({
    super.key,
    required this.item,
    required this.zoom,
  });

  final MediaItem item;

  /// The page's zoom.
  final ValueListenable<PhotoZoom> zoom;

  @override
  ConsumerState<ConnectorOriginalLayer> createState() =>
      _ConnectorOriginalLayerState();
}

class _ConnectorOriginalLayerState
    extends ConsumerState<ConnectorOriginalLayer> {
  /// Set once the diver has zoomed in; zooming back out keeps the original.
  bool _wanted = false;

  /// The row the original is fetched for on this page. The live row the
  /// page hands down changes (a colour saved, a profile edit), and a fetch
  /// keyed by it would drop the original and download it again; only
  /// another photo is another original.
  MediaItem? _source;

  @override
  void initState() {
    super.initState();
    widget.zoom.addListener(_onZoom);
    _wanted = _zoomedIn;
  }

  @override
  void didUpdateWidget(ConnectorOriginalLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoom != widget.zoom) {
      oldWidget.zoom.removeListener(_onZoom);
      widget.zoom.addListener(_onZoom);
    }
    if (oldWidget.item.id != widget.item.id) {
      _wanted = _zoomedIn;
      _source = null;
    }
  }

  @override
  void dispose() {
    widget.zoom.removeListener(_onZoom);
    super.dispose();
  }

  bool get _zoomedIn => widget.zoom.value.scale > connectorOriginalZoom;

  void _onZoom() {
    if (!_wanted && _zoomedIn) setState(() => _wanted = true);
  }

  bool get _canLoad {
    final item = widget.item;
    if (item.isVideo ||
        item.sourceType != MediaSourceType.serviceConnector ||
        item.remoteAssetId == null) {
      return false;
    }
    final signedIn = ref.watch(immichSignedInIdsProvider).value;
    return signedIn?.contains(item.connectorAccountId) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    if (!_wanted || !_canLoad) return const SizedBox.shrink();
    // Drawn with the live row, so its colour correction stays current.
    final item = widget.item;
    final source = _source ??= item;
    final resolved = ref.watch(mediaOriginalOnlyBytesProvider(source)).value;
    final bytes = resolved?.bytes;
    if (resolved == null || resolved.isUnavailable || bytes == null) {
      return const SizedBox.shrink();
    }
    // The same decode bound as the preview's page, so a 50 MP original
    // costs no more memory than the viewer already allows (#4699).
    final bound =
        (MediaQuery.sizeOf(context).longestSide *
                MediaQuery.devicePixelRatioOf(context) *
                viewerZoomHeadroom)
            .round();
    return Image(
      image: ResizeImage(
        MemoryImage(bytes),
        width: bound,
        height: bound,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
      frameBuilder: (context, child, frame, synchronouslyLoaded) =>
          frame == null && !synchronouslyLoaded
          ? const SizedBox.shrink()
          : ColorCorrected(item: item, analysisSource: null, child: child),
    );
  }
}
