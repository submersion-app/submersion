part of 'media_item_view.dart';

// The placeholders MediaItemView draws while it resolves or when an item has
// no still to show, split out to keep media_item_view.dart under the
// 800-line cap.

class _ShimmerThumbnail extends StatelessWidget {
  const _ShimmerThumbnail();
  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    );
  }
}

/// Neutral tile shown for document attachments, whose raw bytes the Image
/// widgets cannot render. The grid stacks its extension badge over this.
class _DocumentThumbnailPlaceholder extends StatelessWidget {
  final MediaItem item;
  const _DocumentThumbnailPlaceholder({required this.item});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              item.isPdf
                  ? Icons.picture_as_pdf_outlined
                  : Icons.description_outlined,
              color: scheme.onSurfaceVariant,
            ),
            if (item.originalFilename != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  item.originalFilename!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Neutral tile shown in place of a decodable image for local videos (whose
/// raw bytes Image.file/Image.memory cannot render). The grid stacks its own
/// videocam badge over this.
class _VideoThumbnailPlaceholder extends StatelessWidget {
  const _VideoThumbnailPlaceholder();
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.movie_outlined, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

final _imageErrorLog = LoggerService.forClass(MediaItemView);

/// Graceful fallback when image bytes fail to decode (corrupt/unsupported), so
/// the raw "Invalid image data" exception never reaches the UI. Shows a
/// broken-image tile rather than the "file not found" placeholder: the file is
/// present, it just couldn't be rendered.
///
/// The underlying error is logged: `errorBuilder` suppresses the framework's
/// own console report, so without this a load/decode failure (sandbox denial,
/// truncated bytes, unsupported codec) leaves no trace anywhere.
Widget _imageError(BuildContext context, Object error, StackTrace? stack) {
  _imageErrorLog.warning(
    'Image failed to load/decode',
    error: error,
    stackTrace: stack,
  );
  final scheme = Theme.of(context).colorScheme;
  return ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Center(
      child: Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
    ),
  );
}
