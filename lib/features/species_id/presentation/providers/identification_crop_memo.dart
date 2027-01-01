import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';

/// A crop's key: its media item and identification.
typedef CropKey = (String mediaId, String identificationId);

/// The crops drawn lately, with the image provider each was drawn with
/// (issue #5996).
///
/// A crop's provider is dropped once its tile scrolls away, so scrolling
/// back read the crop again and showed the placeholder meanwhile. A named
/// identification's crop comes from the logbook as new bytes each time, and
/// a [MemoryImage] is keyed by its bytes, so the picture was decoded again
/// too: the Species list and Species to review redrew every crop they
/// scrolled back to. The same scroll-back for a photo is remembered by the
/// media tile memo (issue #3337); this does it for crops.
class IdentificationCropMemo {
  IdentificationCropMemo({this.maxItems = 500}) : assert(maxItems > 0);

  /// Crops remembered before the one drawn longest ago is forgotten. A
  /// crop is small, so a few screens of them cost little.
  final int maxItems;

  /// Insertion-ordered, re-inserted on every use, so the first key is the
  /// crop drawn longest ago.
  final LinkedHashMap<CropKey, _Drawn> _drawn = LinkedHashMap();

  /// The provider [key] was last drawn with, for a tile whose read is not
  /// back yet; null when it has not been drawn lately.
  ImageProvider? remembered(CropKey key) {
    final drawn = _drawn.remove(key);
    if (drawn == null) return null;
    _drawn[key] = drawn;
    return drawn.provider;
  }

  /// The provider to draw [crop] with: the one [key] was drawn with before
  /// when it is the same picture, so the decoded image is found in the
  /// image cache, else a new one.
  ImageProvider providerFor(CropKey key, IdentificationCropImage crop) {
    final before = _drawn.remove(key);
    final drawn = before != null && before.sameAs(crop)
        ? before
        : _Drawn.of(crop);
    _drawn[key] = drawn;
    while (_drawn.length > maxItems) {
      _drawn.remove(_drawn.keys.first);
    }
    return drawn.provider;
  }

  /// [key] has no crop now: nothing is painted for it from memory.
  void forget(CropKey key) => _drawn.remove(key);
}

class _Drawn {
  const _Drawn(this.crop, this.provider);

  factory _Drawn.of(IdentificationCropImage crop) =>
      _Drawn(crop, switch (crop) {
        CropFile(:final file) => FileImage(file),
        CropBytes(:final bytes) => MemoryImage(bytes),
      });

  final IdentificationCropImage crop;
  final ImageProvider provider;

  bool sameAs(IdentificationCropImage other) => switch ((crop, other)) {
    (CropFile(file: final a), CropFile(file: final b)) => a.path == b.path,
    (CropBytes(bytes: final a), CropBytes(bytes: final b)) =>
      identical(a, b) || listEquals(a, b),
    _ => false,
  };
}

/// One memo for the app, so every list that draws crops shares it.
final identificationCropMemoProvider = Provider<IdentificationCropMemo>(
  (ref) => IdentificationCropMemo(),
);
