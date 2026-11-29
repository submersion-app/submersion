import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The longest edge, in pixels, a Select Photos thumbnail is decoded at. A
/// 120 pt row on a 3x screen; the gallery's own thumbnails are smaller, and
/// a desktop file is the whole photo, which this keeps from being decoded at
/// full size.
const int kPhotoPickerThumbnailDecodeEdge = 360;

/// One asset in the Select Photos grid, with its selection, video and
/// already-linked overlays.
///
/// The thumbnail is decoded inside a square box but keeps its own shape
/// (issue #5178): it used to be forced to 200 by 200 pixels, which squashed
/// every photo that was not square.
class PhotoPickerThumbnail extends ConsumerStatefulWidget {
  const PhotoPickerThumbnail({
    super.key,
    required this.asset,
    required this.isSelected,
    this.alreadyLinked = false,
    this.onDecodedSize,
  });

  final AssetInfo asset;
  final bool isSelected;
  final bool alreadyLinked;

  /// Called once, after the frame, with the size the thumbnail decoded at:
  /// the shape the platform shows the asset at, rotation applied.
  final ValueChanged<Size>? onDecodedSize;

  @override
  ConsumerState<PhotoPickerThumbnail> createState() =>
      _PhotoPickerThumbnailState();
}

class _PhotoPickerThumbnailState extends ConsumerState<PhotoPickerThumbnail> {
  ImageStream? _sizeStream;
  ImageStreamListener? _sizeListener;
  String? _sizeReportedFor;

  @override
  void dispose() {
    _stopSizeWatch();
    super.dispose();
  }

  void _stopSizeWatch() {
    final listener = _sizeListener;
    if (listener != null) _sizeStream?.removeListener(listener);
    _sizeStream = null;
    _sizeListener = null;
  }

  /// Reports [provider]'s decoded size to [PhotoPickerThumbnail.onDecodedSize]
  /// once per asset. The [Image] drawing it resolves the same provider, so
  /// this shares its decode rather than starting another.
  void _watchSize(ImageProvider provider) {
    if (widget.onDecodedSize == null) return;
    final assetId = widget.asset.id;
    if (_sizeReportedFor == assetId) return;
    final stream = provider.resolve(ImageConfiguration.empty);
    if (stream.key == _sizeStream?.key) return;
    _stopSizeWatch();
    final listener = ImageStreamListener((info, _) {
      if (!mounted || _sizeReportedFor == assetId) return;
      _sizeReportedFor = assetId;
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      // A cached image answers synchronously, inside this build, and the
      // grid sets state with the size, so it hears after the frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.asset.id != assetId) return;
        widget.onDecodedSize?.call(size);
      });
      _stopSizeWatch();
    }, onError: (_, _) => _stopSizeWatch());
    _sizeStream = stream;
    _sizeListener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    final thumbnailAsync = ref.watch(assetThumbnailProvider(asset.id));
    final colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      label: widget.alreadyLinked
          ? context.l10n.media_photoPicker_thumbnailAlreadyLinkedLabel
          : widget.isSelected
          ? context.l10n.media_photoPicker_thumbnailToggleSelectedLabel
          : context.l10n.media_photoPicker_thumbnailToggleLabel,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.r4),
            child: thumbnailAsync.when(
              data: (bytes) {
                if (bytes == null) return _placeholder(colorScheme);
                final provider = _decodeProvider(bytes);
                _watchSize(provider);
                return Image(
                  image: provider,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) =>
                      _placeholder(colorScheme),
                );
              },
              loading: () => Container(
                color: colorScheme.surfaceContainerHighest,
                child: const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (error, stack) => _placeholder(colorScheme),
            ),
          ),
          if (widget.isSelected)
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.r4),
                border: Border.all(color: colorScheme.primary, width: 3),
                color: colorScheme.primary.withValues(alpha: 0.2),
              ),
            ),
          if (widget.isSelected)
            Positioned(
              top: Spacing.s4,
              right: Spacing.s4,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check,
                  size: 16,
                  color: colorScheme.onPrimary,
                ),
              ),
            ),
          if (asset.isVideo)
            _VideoBadge(durationSeconds: asset.durationSeconds),
          if (widget.alreadyLinked)
            Container(
              decoration: BoxDecoration(
                color: colorScheme.scrim.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(Radii.r4),
              ),
              child: Center(
                child: Icon(
                  Icons.link,
                  color: blackOrWhiteOn(
                    colorScheme.scrim,
                  ).withValues(alpha: 0.7),
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// [bytes] decoded to fit within a [kPhotoPickerThumbnailDecodeEdge]
  /// square, keeping their shape and never enlarged.
  static ImageProvider _decodeProvider(Uint8List bytes) => ResizeImage(
    MemoryImage(bytes),
    width: kPhotoPickerThumbnailDecodeEdge,
    height: kPhotoPickerThumbnailDecodeEdge,
    policy: ResizeImagePolicy.fit,
  );

  Widget _placeholder(ColorScheme colorScheme) => Container(
    color: colorScheme.surfaceContainerHighest,
    child: Icon(Icons.photo, color: colorScheme.onSurfaceVariant),
  );
}

/// The camera mark and running time on a video's thumbnail.
class _VideoBadge extends StatelessWidget {
  const _VideoBadge({required this.durationSeconds});

  final int? durationSeconds;

  @override
  Widget build(BuildContext context) {
    final seconds = durationSeconds;
    final theme = Theme.of(context);
    // The badge sits on the photo, whatever its colours, so it takes the
    // scrim in every theme rather than a surface role.
    final scrim = theme.colorScheme.scrim;
    final foreground = blackOrWhiteOn(scrim);
    return Positioned(
      bottom: Spacing.s4,
      left: Spacing.s4,
      child: Container(
        padding: const EdgeInsets.all(Spacing.s4),
        decoration: BoxDecoration(
          color: scrim.withValues(alpha: 0.54),
          borderRadius: BorderRadius.circular(Radii.r4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.videocam, size: 14, color: foreground),
            if (seconds != null) ...[
              const SizedBox(width: Spacing.s2),
              Text(
                _formatDuration(seconds),
                // A narrow tile has little room beside the camera mark, so
                // the running time keeps the badge's old 10 pt size.
                style: theme.textTheme.labelSmall?.copyWith(
                  color: foreground,
                  fontSize: 10,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }
}
