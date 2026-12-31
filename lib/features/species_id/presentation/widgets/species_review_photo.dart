import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/helpers/face_box_geometry.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';

/// One photo or video of a review row, as large as its space allows
/// (issue #5340): a photo whole with the animal boxed when this device
/// knows where it is, else the animal's crop, else the item itself.
class SpeciesReviewPhoto extends ConsumerStatefulWidget {
  const SpeciesReviewPhoto({
    super.key,
    required this.item,
    @visibleForTesting this.debugImageSize,
  });

  final ReviewItem item;

  /// The photo's decoded size, for a test with no image to decode.
  final Size? debugImageSize;

  @override
  ConsumerState<SpeciesReviewPhoto> createState() => _SpeciesReviewPhotoState();
}

class _SpeciesReviewPhotoState extends ConsumerState<SpeciesReviewPhoto> {
  Size? _imageSize;

  /// The photo could not be drawn here (not on this device, say): its
  /// crop stands in for it.
  var _failed = false;

  @override
  void didUpdateWidget(SpeciesReviewPhoto old) {
    super.didUpdateWidget(old);
    // Another photo: its size is learned afresh.
    if (old.item.media.id != widget.item.media.id) {
      _imageSize = null;
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final crop = item.cropIdentificationId;
    // A video's box is a moment of it; its crop shows that moment.
    if (item.media.mediaType == MediaType.video) {
      return crop != null ? _crop(crop) : _whole(thumbnail: true);
    }
    if (crop == null) return _whole();
    if (_failed) return _crop(crop);
    final box = ref.watch(reviewBoxProvider((item.media.id, crop)));
    final found = box.value;
    if (found == null && !box.isLoading) return _crop(crop);
    // One shape while the box loads and once it is known, so the photo is
    // not drawn afresh when the box arrives.
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          _whole(),
          if (found != null) ?_boxOver(found, constraints.biggest),
        ],
      ),
    );
  }

  Widget _crop(String identificationId) => IdentificationCrop(
    mediaId: widget.item.media.id,
    identificationId: identificationId,
    fit: BoxFit.contain,
    showReason: true,
  );

  Widget _whole({bool thumbnail = false}) => MediaItemView(
    item: widget.item.media,
    fit: BoxFit.contain,
    thumbnail: thumbnail,
    onImageSize: (size) {
      if (mounted && size != _imageSize) setState(() => _imageSize = size);
    },
    onImageFailed: () {
      if (mounted && !_failed) setState(() => _failed = true);
    },
  );

  /// The box over the photo as it is drawn, once its size is known.
  Widget? _boxOver(IdentificationBox box, Size view) {
    final image = widget.debugImageSize ?? _imageSize;
    if (image == null || image.isEmpty) return null;
    final shown = containedImageRect(image, view);
    final scheme = Theme.of(context).colorScheme;
    return Positioned.fromRect(
      rect: Rect.fromLTWH(
        shown.left + box.x * shown.width,
        shown.top + box.y * shown.height,
        box.width * shown.width,
        box.height * shown.height,
      ),
      // The primary line inside a halo of the surface colour, so the box
      // shows over dark water and pale sand alike.
      child: IgnorePointer(
        child: DecoratedBox(
          key: const ValueKey('species_review_box'),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.surface, width: 2),
            borderRadius: BorderRadius.circular(Radii.r6),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: scheme.primary, width: 2),
              borderRadius: BorderRadius.circular(Radii.r4),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
