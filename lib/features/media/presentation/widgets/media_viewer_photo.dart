import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_tile_image_memo.dart';
import 'package:submersion/features/media/presentation/widgets/color_corrected.dart';
import 'package:submersion/features/media/presentation/widgets/library_thumbnail_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_still_loading.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';

/// The size, in points, a viewer page asks a thumbnail for when none is in
/// memory. The gallery's middle size: sharp enough scaled up to a screen for
/// the moment it shows, and quick to fetch.
const Size kViewerStandInTarget = Size(400, 400);

/// A photo on a full-size viewer page: the full image, with its thumbnail
/// scaled up in the same place until that has decoded (issue #3338).
///
/// The page stays black until there is something to show. A thumbnail still
/// in memory shows on the first frame; otherwise one is asked for as a
/// gallery tile would, beside the full image and never ahead of it. An
/// original on a slow share, in iCloud or in the media store can take
/// seconds, and its thumbnail is often on this device already. One slow
/// enough to be given up on keeps the thumbnail, with a label that retries.
class MediaViewerPhoto extends ConsumerStatefulWidget {
  /// Keyed by the photo: the viewers build pages by index, so when the list
  /// shifts under one (an Unlink, a delete elsewhere) the photo now there
  /// must not show the last one's thumbnail.
  MediaViewerPhoto({required this.item, this.onImageSize})
    : super(key: ValueKey(item.id));

  final MediaItem item;

  /// The full image's [MediaItemView.onImageSize]. Never the stand-in's; a
  /// thumbnail that is all there is has the same shape.
  final ValueChanged<Size>? onImageSize;

  @override
  ConsumerState<MediaViewerPhoto> createState() => _MediaViewerPhotoState();
}

class _MediaViewerPhotoState extends ConsumerState<MediaViewerPhoto> {
  /// The full image is on screen, or never will be: no stand-in from here.
  bool _settled = false;

  /// The thumbnail in memory when the page was last built.
  ImageProvider? _remembered;

  /// Memory had none, so one is being asked for.
  bool _asked = false;

  /// The size of the thumbnail asked for, once it has decoded.
  Size? _arrived;

  /// What the photo library said, when the full image is only a thumbnail
  /// (issue #5815), and the size it was drawn at.
  UnavailableKind? _thumbnailOnly;
  Size? _drawn;

  @override
  void initState() {
    super.initState();
    _askUnlessShown();
  }

  /// A row re-linked while its photo loads starts afresh: the thumbnail
  /// shown, or on its way, is of the file it pointed at before.
  @override
  void didUpdateWidget(MediaViewerPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sourceOf(oldWidget.item) == _sourceOf(widget.item)) return;
    _remembered = null;
    _asked = false;
    _arrived = null;
    _thumbnailOnly = null;
    _askUnlessShown();
  }

  /// Where [item]'s picture comes from.
  static Object _sourceOf(MediaItem item) => (
    item.sourceType,
    item.platformAssetId,
    item.localPath,
    item.filePath,
    item.bookmarkRef,
    item.url,
    item.remoteAssetId,
  );

  /// Asks for a thumbnail once a frame has shown it is needed.
  ///
  /// [WidgetsBinding.endOfFrame] resumes after that frame's callbacks, where
  /// a full image already in memory reports itself ready, so such a page
  /// asks for nothing.
  Future<void> _askUnlessShown() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _settled || _remembered != null) return;
    setState(() => _asked = true);
  }

  void _settle([Size? drawn]) {
    if (!mounted || (_settled && drawn == _drawn)) return;
    setState(() {
      _settled = true;
      _drawn = drawn;
    });
  }

  /// Only a photo that is likely to appear: an orphaned row's answer is most
  /// likely the missing-file message, and a picture before it would only
  /// flash (as in [MediaItemView]).
  bool get _wantsStandIn =>
      !_settled &&
      !widget.item.isOrphaned &&
      !widget.item.isVideo &&
      !widget.item.isDocument;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (_wantsStandIn)
        // A picture of what is coming, not a control: the tile under it
        // would take taps to retry, and be read out as well as the photo.
        IgnorePointer(
          key: const ValueKey('viewer_stand_in'),
          child: ExcludeSemantics(child: _standIn()),
        ),
      MediaItemView(
        key: const ValueKey('viewer_full_image'),
        item: widget.item,
        fit: BoxFit.contain,
        showAccessActions: true,
        fades: false,
        onImageSize: widget.onImageSize,
        onImageReady: (_, size) => _settle(size),
        onImageFailed: _settle,
        onLibraryThumbnail: (failure) {
          if (failure != _thumbnailOnly) {
            setState(() => _thumbnailOnly = failure);
          }
        },
        stillFetchingBuilder: _stillLoading,
      ),
      if ((_thumbnailOnly, _drawn) case (final failure?, final drawn?))
        LibraryThumbnailNotice(
          item: widget.item,
          picture: drawn,
          failure: failure,
        ),
    ],
  );

  /// A full image that is slow to download, which [retry] asks for again: a
  /// label with the thumbnail, or the usual tile when there is none.
  Widget _stillLoading(VoidCallback retry) {
    final remembered = _remembered;
    final picture = !_wantsStandIn
        ? null
        : _arrived ?? (remembered == null ? null : _decodedSize(remembered));
    return picture == null
        ? UnavailableMediaPlaceholder(
            data: const UnavailableData(kind: UnavailableKind.stillFetching),
            onMessageTap: retry,
          )
        : MediaViewerStillLoading(picture: picture, onRetry: retry);
  }

  /// The size of [provider]'s image, which is in memory and so answers at
  /// once; null if it has just left.
  static Size? _decodedSize(ImageProvider provider) {
    Size? size;
    final listener = ImageStreamListener((info, _) {
      size = Size(info.image.width.toDouble(), info.image.height.toDouble());
      info.dispose();
    }, onError: (_, _) {});
    provider.resolve(ImageConfiguration.empty)
      ..addListener(listener)
      ..removeListener(listener);
    return size;
  }

  Widget _standIn() {
    if (!_asked) {
      final remembered = _remembered = ref
          .watch(mediaTileImageMemoProvider)
          .cachedThumbnail(widget.item);
      if (remembered == null) return const SizedBox.shrink();
      return ColorCorrected(
        item: widget.item,
        analysisSource: remembered,
        child: Image(image: remembered, fit: BoxFit.contain),
      );
    }
    // Unseen until it has decoded, so a tile's placeholder and its failures
    // never show on the viewer's black page.
    return Opacity(
      opacity: _arrived == null ? 0 : 1,
      child: MediaItemView(
        item: widget.item,
        fit: BoxFit.contain,
        thumbnail: true,
        targetSize: kViewerStandInTarget,
        fades: false,
        onImageReady: (_, size) {
          if (mounted) setState(() => _arrived = size);
        },
      ),
    );
  }
}
