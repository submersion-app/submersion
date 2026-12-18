import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One picture of a species, as the strip under its hero and the cover
/// sheet show it (issues #5027, #5771): a crop of the animal, or a tagged
/// photo with no crop.
class SpeciesStripEntry {
  const SpeciesStripEntry({
    required this.key,
    required this.mediaId,
    this.crop,
    this.photo,
    required this.isCover,
  });

  /// The crop's identification id, or the photo's media id.
  final String key;
  final String mediaId;
  final SpeciesCrop? crop;
  final MediaItem? photo;
  final bool isCover;
}

/// The species' [crops] and [uncropped] photos as entries, the cover first
/// and the rest in their order.
///
/// A cover may name a smaller animal on a photo the strip shows by another
/// crop; then the photo's own tile is the cover.
List<SpeciesStripEntry> speciesStripEntries({
  required List<SpeciesCrop> crops,
  required List<MediaItem> uncropped,
  String? coverMediaId,
  String? coverIdentificationId,
}) {
  bool isCover({String? identificationId, required String mediaId}) {
    if (coverMediaId != mediaId) return false;
    final inStrip = crops.any(
      (c) => c.identificationId == coverIdentificationId,
    );
    return inStrip ? coverIdentificationId == identificationId : true;
  }

  final entries = [
    for (final crop in crops)
      SpeciesStripEntry(
        key: crop.identificationId,
        mediaId: crop.mediaId,
        crop: crop,
        isCover: isCover(
          identificationId: crop.identificationId,
          mediaId: crop.mediaId,
        ),
      ),
    for (final item in uncropped)
      SpeciesStripEntry(
        key: item.id,
        mediaId: item.id,
        photo: item,
        isCover: isCover(mediaId: item.id),
      ),
  ];
  return [
    ...entries.where((e) => e.isCover),
    ...entries.where((e) => !e.isCover),
  ];
}

/// The picture of an [entry], filling its parent: the crop or the photo,
/// a play mark on a video crop, and a star on the cover.
class SpeciesStripThumb extends StatelessWidget {
  const SpeciesStripThumb({super.key, required this.entry});

  final SpeciesStripEntry entry;

  @override
  Widget build(BuildContext context) {
    final crop = entry.crop;
    final photo = entry.photo;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (crop != null)
          IdentificationCrop(
            mediaId: crop.mediaId,
            identificationId: crop.identificationId,
          )
        else if (photo != null)
          MediaItemView(
            item: photo,
            fit: BoxFit.cover,
            thumbnail: true,
            targetSize: const Size(200, 200),
          ),
        if (crop != null && crop.isVideo)
          const PositionedDirectional(
            bottom: Spacing.s4,
            end: Spacing.s4,
            child: Icon(Icons.play_circle_fill, size: 20, color: Colors.white),
          ),
        if (entry.isCover)
          PositionedDirectional(
            top: Spacing.s4,
            start: Spacing.s4,
            child: Tooltip(
              message: context.l10n.marineLife_speciesDetail_cover,
              child: const Icon(Icons.star, size: 18, color: Colors.amber),
            ),
          ),
      ],
    );
  }
}
