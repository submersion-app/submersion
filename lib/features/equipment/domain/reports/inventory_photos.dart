import 'dart:math';
import 'dart:typed_data';

import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The most photos of one item the inventory prints: its cover and the
/// newest of the rest.
const inventoryPhotosPerItem = 4;

/// The longest edge a printed photo is scaled to while the inventory holds
/// few photos, and the floor it never shrinks below, so a serial label stays
/// readable.
const inventoryPhotoMaxEdge = 1000;
const inventoryPhotoMinEdge = 600;

/// How many photos print at [inventoryPhotoMaxEdge] within the inventory's
/// budget of about 20 MB, at about 150 KB a photo.
const inventoryPhotoBudgetCount = 133;

const inventoryPhotoJpegQuality = 80;

/// One photo as printed: a small JPEG, or null when this device could not
/// read it, which prints as an empty frame.
class InventoryPhoto {
  const InventoryPhoto(Uint8List this.jpeg);

  const InventoryPhoto.unavailable() : jpeg = null;

  final Uint8List? jpeg;

  bool get isAvailable => jpeg != null;
}

/// The photos one item prints, in order.
class InventoryItemPhotos {
  const InventoryItemPhotos({
    required this.photos,
    required this.firstIsCover,
    required this.leftOut,
  });

  final List<InventoryPhoto> photos;

  /// Whether [photos] starts with the item's chosen cover.
  final bool firstIsCover;

  /// Photos the item has beyond [inventoryPhotosPerItem].
  final int leftOut;

  /// The photo that stands for the item in the table, or null.
  InventoryPhoto? get cover =>
      firstIsCover && photos.isNotEmpty ? photos.first : null;
}

/// The photos of one item the inventory prints, from its identification
/// photos ([identification], newest first) and its valid [cover]: the cover
/// first, then the newest, at most [inventoryPhotosPerItem]. Videos never
/// print, and a cover that is no longer one of the photos counts as none.
({List<MediaItem> picked, bool firstIsCover, int leftOut}) pickInventoryPhotos(
  List<MediaItem> identification,
  MediaItem? cover,
) {
  final stills = [
    for (final item in identification)
      if (item.mediaType == MediaType.photo) item,
  ];
  final coverStill = cover == null
      ? null
      : stills.where((item) => item.id == cover.id).firstOrNull;
  final ordered = [
    ?coverStill,
    for (final item in stills)
      if (item.id != coverStill?.id) item,
  ];
  return (
    picked: ordered.take(inventoryPhotosPerItem).toList(),
    firstIsCover: coverStill != null,
    leftOut: max(0, ordered.length - inventoryPhotosPerItem),
  );
}

/// The longest edge, in pixels, every photo of an inventory holding
/// [photoCount] photos is scaled to. A JPEG's size follows its pixel count,
/// so past [inventoryPhotoBudgetCount] photos the edge shrinks with the
/// square root of the count and the total stays near the budget, down to
/// [inventoryPhotoMinEdge].
int inventoryPhotoEdge(int photoCount) {
  if (photoCount <= inventoryPhotoBudgetCount) return inventoryPhotoMaxEdge;
  final edge =
      (inventoryPhotoMaxEdge * sqrt(inventoryPhotoBudgetCount / photoCount))
          .round();
  return edge.clamp(inventoryPhotoMinEdge, inventoryPhotoMaxEdge);
}
