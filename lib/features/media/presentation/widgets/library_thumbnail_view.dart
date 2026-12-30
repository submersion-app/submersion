import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_notice.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Thumbnail only. ..." under a soft picture of a photo library item,
/// saying where its full copy is (issue #5815).
class LibraryThumbnailNotice extends ConsumerWidget {
  const LibraryThumbnailNotice({
    super.key,
    required this.item,
    required this.picture,
    required this.failure,
  });

  final MediaItem item;

  /// The thumbnail's size.
  final Size picture;

  /// What this device's photo library said about the full copy.
  final UnavailableKind failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final type = item.isVideo ? 'video' : 'photo';
    final origin = item.originDeviceId;
    final device = origin == null
        ? null
        : ref.watch(originDeviceLabelProvider(origin));
    return MediaViewerNotice(
      picture: picture,
      icon: Icons.photo_size_select_small,
      text: switch ((ref.watch(photoLibraryKindProvider), failure)) {
        // The full copy may be right here, so say what is in the way.
        (_, UnavailableKind.accessDenied) =>
          l10n.media_unavailablePlaceholder_accessDenied,
        (PhotoLibraryKind.apple, UnavailableKind.notFound) =>
          l10n.media_viewer_thumbnailOnly_goneApple(type),
        (
          PhotoLibraryKind.android,
          UnavailableKind.notFound || UnavailableKind.keptAsThumbnail,
        ) =>
          l10n.media_viewer_thumbnailOnly_goneAndroid(type),
        _ when device != null && device.isNotEmpty =>
          l10n.media_viewer_thumbnailOnly_onDevice(device, type),
        _ => l10n.media_viewer_thumbnailOnly_elsewhere(type),
      },
    );
  }
}

/// A photo library video's still on a full-size viewer page, with a
/// [LibraryThumbnailNotice] when the media store holds nothing more of it.
///
/// Asks only for the still: the video itself may be gigabytes in iCloud.
class LibraryThumbnailView extends StatefulWidget {
  LibraryThumbnailView({
    required this.item,
    this.unavailable,
    this.showAccessActions = false,
  }) : super(key: ValueKey('library_thumbnail_${item.id}'));

  final MediaItem item;

  /// Shown in place of anything but the store's thumbnail: a still this
  /// device's own library gave explains nothing about a video that will not
  /// play. Null shows whatever there is.
  final Widget? unavailable;

  /// [MediaItemView.showAccessActions].
  final bool showAccessActions;

  @override
  State<LibraryThumbnailView> createState() => _LibraryThumbnailViewState();
}

class _LibraryThumbnailViewState extends State<LibraryThumbnailView> {
  bool _answered = false;
  UnavailableKind? _failure;
  Size? _picture;

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    final picture = _picture;
    if (_answered && failure == null) {
      if (widget.unavailable case final unavailable?) return unavailable;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaItemView(
          item: widget.item,
          fit: BoxFit.contain,
          thumbnail: true,
          targetSize: displaySizeInPointsOf(context),
          showAccessActions: widget.showAccessActions,
          onLibraryThumbnail: (failure) => setState(() {
            _answered = true;
            _failure = failure;
          }),
          onImageReady: (_, size) {
            if (mounted) setState(() => _picture = size);
          },
        ),
        if (failure != null && picture != null)
          LibraryThumbnailNotice(
            item: widget.item,
            picture: picture,
            failure: failure,
          ),
      ],
    );
  }
}
