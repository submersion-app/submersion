import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';

/// Reads a photo as its editing sitting holds it (issue #4527): the row, its
/// species and people tags, and its dive's media time shift.
class PhotoRecordReader {
  PhotoRecordReader({
    required MediaRepository media,
    required MediaSpeciesRepository species,
    required MediaPeopleRepository people,
    required TagLinkRepository tags,
    MediaGearRepository? gear,
    MediaItem? Function(String mediaId)? unstored,
  }) : _media = media,
       _unstored = unstored,
       _gear = gear ?? MediaGearRepository(),
       _species = species,
       _people = people,
       _tags = tags;

  final MediaRepository _media;
  final MediaSpeciesRepository _species;
  final MediaPeopleRepository _people;
  final TagLinkRepository _tags;
  final MediaGearRepository _gear;

  /// A photo shown but not stored (an Immich photo): it reads with no tags,
  /// and saving a species on it stores it.
  final MediaItem? Function(String mediaId)? _unstored;

  AppDatabase get _db => DatabaseService.instance.database;

  /// Null when the media row does not exist and the photo is not one shown
  /// unstored. [diverId] scopes the people tags to the active diver's
  /// buddies, as the viewer's chips are.
  Future<PhotoRecord?> read(String mediaId, {required String? diverId}) async {
    final item = await _media.getMediaById(mediaId);
    if (item == null) {
      final shown = _unstored?.call(mediaId);
      return shown == null
          ? null
          : PhotoRecord(item: shown, species: const [], people: const []);
    }
    final species = await _species.getTagChipsForMedia(mediaId);
    final people = await _people.getChipsForMedia(mediaId, diverId: diverId);
    final tags = await _tags.getTagsFor(mediaId);
    final gearIds = await _gear.gearIdsFor(mediaId);
    final diveId = item.diveId;
    return PhotoRecord(
      tags: tags,
      gearIds: gearIds,
      item: item,
      species: species,
      people: people,
      diveShiftSeconds: diveId == null ? null : await _diveShift(diveId),
    );
  }

  /// The dive's shift, read on its own: the dive repository's read brings
  /// the whole profile with it.
  Future<int?> _diveShift(String diveId) async {
    final dives = _db.dives;
    final row =
        await (_db.selectOnly(dives)
              ..addColumns([dives.mediaTimeOffsetSeconds])
              ..where(dives.id.equals(diveId)))
            .getSingleOrNull();
    return row?.read(dives.mediaTimeOffsetSeconds);
  }
}
