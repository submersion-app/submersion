import 'package:equatable/equatable.dart';

import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/presentation/editing/species_card_ids.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The held change of a species' cover chosen on its page (issue #5916):
/// changing the cover is editing, so it waits for Save, and Cancel drops it,
/// as a gear or site cover does.
const String speciesCoverKey = 'species.cover';

const String _choiceKey = 'species.cover.choice';
const String _writtenKey = 'species.cover.written';

/// A cover chosen in the sitting, not yet written.
sealed class HeldSpeciesCover extends Equatable {
  const HeldSpeciesCover();
}

/// One of the species' own pictures: a crop when [identificationId] is set,
/// else the whole photo.
class HeldTileCover extends HeldSpeciesCover {
  const HeldTileCover({required this.mediaId, this.identificationId});

  final String mediaId;
  final String? identificationId;

  @override
  List<Object?> get props => [mediaId, identificationId];
}

/// No chosen cover: the app's own pick stands for the species.
class HeldAutomaticCover extends HeldSpeciesCover {
  const HeldAutomaticCover();

  @override
  List<Object?> get props => const [];
}

/// A picture from outside the app, adopted at Save; [preview] is an unsaved
/// item of it, for the page to show meanwhile.
class HeldOutsideCover extends HeldSpeciesCover {
  const HeldOutsideCover({required this.asset, required this.preview});

  final AssetInfo asset;
  final MediaItem preview;

  @override
  List<Object?> get props => [asset.id, asset.filePath, preview.id];
}

/// The cover the sitting will write at Save, or null when none is held.
HeldSpeciesCover? heldSpeciesCover(EditSession<Species> session) =>
    session.isDisposed ? null : session.recall<HeldSpeciesCover>(_choiceKey);

/// The media id the sitting's cover write made the cover, for the upload
/// that waits for the commit; null when it wrote none (or cleared it).
String? speciesCoverWritten(EditSession<Species> session) =>
    session.isDisposed ? null : session.recall<String>(_writtenKey);

/// Holds [cover] as the species' cover, replacing any held before: one
/// change of the header. A choice that is the [stored] cover (or the app's
/// pick with none stored) holds nothing, so choosing back undoes the
/// change. [diverId] reads the active diver, at Save. At Save it is written
/// inside the sitting's transaction with its
/// upload left for after the commit, so a failed save leaves the old cover
/// and queues nothing.
void holdSpeciesCover(
  EditSession<Species> session,
  HeldSpeciesCover cover, {
  SpeciesCover? stored,
  required String? Function() diverId,
  required SpeciesCoverAdopter adopter,
  required SpeciesCoverRepository covers,
}) {
  if (session.isDisposed || session.isFrozen) return;
  if (_isStored(cover, stored)) {
    releaseSpeciesCover(session);
    return;
  }
  final speciesId = session.stored.id;
  session.remember(_choiceKey, cover);
  session.holdChange(
    speciesCoverKey,
    cardId: SpeciesCardId.header.name,
    write: () async {
      session.remember(_writtenKey, null);
      // The diver active at Save, whose cover it becomes, whoever was
      // active when it was chosen.
      final diver = diverId();
      if (diver == null) {
        throw StateError('No active diver to set the species cover for');
      }
      final written = await _write(
        cover,
        diverId: diver,
        speciesId: speciesId,
        adopter: adopter,
        covers: covers,
      );
      session.remember(_writtenKey, written);
    },
  );
}

/// Drops the held cover; the stored one stands.
void releaseSpeciesCover(EditSession<Species> session) {
  if (session.isDisposed || session.isFrozen) return;
  session.remember(_choiceKey, null);
  session.releaseWrite(speciesCoverKey);
}

/// Writes [cover] and answers the media id it made the cover, null when it
/// cleared it. Queues no upload: that waits for the commit.
Future<String?> _write(
  HeldSpeciesCover cover, {
  required String diverId,
  required String speciesId,
  required SpeciesCoverAdopter adopter,
  required SpeciesCoverRepository covers,
}) async {
  switch (cover) {
    case HeldTileCover(:final mediaId, :final identificationId):
      await adopter.useTile(
        diverId: diverId,
        speciesId: speciesId,
        mediaId: mediaId,
        identificationId: identificationId,
        queueUpload: false,
      );
      return mediaId;
    case HeldAutomaticCover():
      await covers.clearCover(diverId: diverId, speciesId: speciesId);
      return null;
    case HeldOutsideCover(:final asset):
      return adopter.adopt(
        diverId: diverId,
        speciesId: speciesId,
        asset: asset,
        queueUpload: false,
      );
  }
}

bool _isStored(HeldSpeciesCover cover, SpeciesCover? stored) => switch (cover) {
  HeldTileCover(:final mediaId, :final identificationId) =>
    stored != null &&
        stored.mediaId == mediaId &&
        stored.identificationId == identificationId,
  HeldAutomaticCover() => stored == null,
  HeldOutsideCover() => false,
};
