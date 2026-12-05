import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merge.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart'
    show TagScope;
import 'package:uuid/uuid.dart';

/// The id of the species tag a merge carries onto [twinId] (issue #5404).
///
/// Every polling device runs the same merge, so the tag it writes has to be
/// the same row on each: sync then upserts one tag instead of keeping one per
/// device. The name string is frozen.
String mergedSpeciesTagId(String twinId, String speciesId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:merged-species-tag:$twinId:$speciesId',
);

/// Merges rows an earlier poll duplicated (issue #5404): what the diver
/// gave the missing row goes to its active twin, and the missing row is
/// removed as Unlink removes it, all as one History entry.
///
/// The twin keeps its dive: it follows the corrected capture time. Carried
/// over, never overwriting what the twin has:
/// - species tags (a confirmed one confirms the twin's app tag), linked to
///   the missing row's sighting only when both rows are on the same dive;
/// - people, tags and gear;
/// - caption when the twin has none, favourite when either is, and the
///   moment set on the profile when both rows are on the same dive;
/// - species ID decisions, onto the twin's undecided identification of the
///   same animal (boxes overlapping), so nothing is confirmed twice.
class ManifestDuplicateMerger {
  ManifestDuplicateMerger({
    required Future<void> Function(List<String> mediaIds) unlink,
    MediaRepository? media,
    MediaSpeciesRepository? species,
    MediaPeopleRepository? people,
    TagLinkRepository? tags,
    MediaGearRepository? gear,
    MediaIdentificationRepository? identifications,
    AppDatabase? Function()? database,
  }) : _unlink = unlink,
       _media = media ?? MediaRepository(),
       _species = species ?? MediaSpeciesRepository(),
       _people = people ?? MediaPeopleRepository(),
       _tags = tags ?? TagLinkRepository(TagScope.media),
       _gear = gear ?? MediaGearRepository(),
       _identifications = identifications ?? MediaIdentificationRepository(),
       _database = database ?? (() => DatabaseService.instance.databaseOrNull);

  /// How much two boxes must overlap to be the same animal. Both rows were
  /// analysed from the same photo, so the same animal's boxes nearly match.
  static const sameAnimalOverlap = 0.5;

  final Future<void> Function(List<String> mediaIds) _unlink;
  final MediaRepository _media;
  final MediaSpeciesRepository _species;
  final MediaPeopleRepository _people;
  final TagLinkRepository _tags;
  final MediaGearRepository _gear;
  final MediaIdentificationRepository _identifications;
  final AppDatabase? Function() _database;

  final _log = LoggerService.forClass(ManifestDuplicateMerger);

  /// Merges [pairs]; how many missing rows were removed. A pair that fails
  /// to carry over keeps its missing row, so nothing the diver gave it is
  /// lost; the next poll tries again.
  Future<int> merge(List<ManifestDuplicate> pairs) async {
    if (pairs.isEmpty) return 0;
    final db = _database();
    return ChangeLogScope.automatic(
      db,
      label: ChangeLogLabels.mediaRepair,
      body: () async {
        final merged = <String>[];
        for (final pair in pairs) {
          try {
            await _carry(db, pair);
            merged.add(pair.missing.id);
          } on Object catch (e, stack) {
            _log.warning(
              'Could not merge ${pair.missing.id} into ${pair.twin.id}',
              error: e,
              stackTrace: stack,
            );
          }
        }
        await _unlink(merged);
        return merged.length;
      },
    );
  }

  Future<void> _carry(AppDatabase? db, ManifestDuplicate pair) async {
    final missing = pair.missing;
    final twin = pair.twin;
    final sameDive = missing.diveId != null && missing.diveId == twin.diveId;

    for (final tag in await _species.getTagsForMedia(missing.id)) {
      final had = await _species.findTag(twin.id, tag.speciesId);
      if (had == null) {
        await _species.addTag(
          id: mergedSpeciesTagId(twin.id, tag.speciesId),
          mediaId: twin.id,
          speciesId: tag.speciesId,
          sightingId: sameDive ? tag.sightingId : null,
          unconfirmed: tag.unconfirmed,
          createdSighting: sameDive && tag.createdSighting,
          createdSpecies: tag.createdSpecies,
        );
      } else if (had.unconfirmed && !tag.unconfirmed) {
        await _species.confirmTag(
          mediaId: twin.id,
          speciesId: tag.speciesId,
          sightingId: sameDive ? tag.sightingId : null,
        );
      } else if (had.unconfirmed && tag.unconfirmed) {
        // Both are the app's: what the missing row's tag created goes with
        // the twin's, so rejecting it there takes that too.
        await _species.handOverCreatedMarks(
          had.id,
          // The sighting's mark only to a tag of that same sighting.
          sighting:
              tag.createdSighting &&
              tag.sightingId != null &&
              had.sightingId == tag.sightingId,
          species: tag.createdSpecies,
        );
      }
    }

    if (db != null) {
      final people = await (db.select(
        db.mediaPeople,
      )..where((p) => p.mediaId.equals(missing.id))).get();
      // Someone already tagged on the twin keeps the twin's tag and box.
      final onTwin = {
        for (final p in await (db.select(
          db.mediaPeople,
        )..where((p) => p.mediaId.equals(twin.id))).get())
          p.buddyId ?? 'diver:${p.diverId}',
      };
      for (final p in people) {
        if (onTwin.contains(p.buddyId ?? 'diver:${p.diverId}')) continue;
        final x = p.bboxX;
        final y = p.bboxY;
        final w = p.bboxWidth;
        final h = p.bboxHeight;
        await _people.addTag(
          mediaId: twin.id,
          buddyId: p.buddyId,
          diverId: p.diverId,
          box: x == null || y == null || w == null || h == null
              ? null
              : FaceBox(x: x, y: y, width: w, height: h),
          videoPosition: p.videoPositionMs == null
              ? null
              : Duration(milliseconds: p.videoPositionMs!),
        );
      }
    }

    final tagIds = (await _tags.getTagIdsByItem([missing.id]))[missing.id];
    if (tagIds != null && tagIds.isNotEmpty) {
      await _tags.addTags([twin.id], tagIds);
    }
    final gearIds = await _gear.gearIdsFor(missing.id);
    if (gearIds.isNotEmpty) await _gear.addGear([twin.id], gearIds);

    // Decided on the twin as it is now, not as the poll saw it.
    final current = await _media.getMediaById(twin.id);
    if (current != null) {
      final caption = missing.caption;
      final takeCaption =
          (current.caption == null || current.caption!.trim().isEmpty) &&
          caption != null &&
          caption.trim().isNotEmpty;
      final takeFavourite = missing.isFavorite && !current.isFavorite;
      // A moment the diver set on the profile only means something on the
      // dive it was set on.
      final takeMoment =
          sameDive &&
          current.manualElapsedSeconds == null &&
          missing.manualElapsedSeconds != null;
      if (takeCaption || takeFavourite || takeMoment) {
        await _media.updateMedia(
          current.copyWith(
            caption: takeCaption ? caption : current.caption,
            isFavorite: current.isFavorite || missing.isFavorite,
            manualElapsedSeconds: takeMoment
                ? missing.manualElapsedSeconds
                : current.manualElapsedSeconds,
          ),
        );
      }
    }

    await _carryDecisions(missing.id, twin.id);
  }

  /// Each decision on the missing row's identifications goes to the twin's
  /// undecided identification of the same animal.
  Future<void> _carryDecisions(String missingId, String twinId) async {
    final decided = [
      for (final i in await _identifications.forMedia(missingId))
        if (i.decision != IdentificationDecision.undecided) i,
    ];
    if (decided.isEmpty) return;
    final open = [
      for (final i in await _identifications.forMedia(twinId))
        if (i.decision == IdentificationDecision.undecided) i,
    ];
    final changed = <MediaIdentification>[];
    for (final d in decided) {
      MediaIdentification? match;
      var best = sameAnimalOverlap;
      for (final o in open) {
        final overlap = o.box.iou(d.box);
        if (overlap >= best) {
          best = overlap;
          match = o;
        }
      }
      if (match == null) continue;
      open.remove(match);
      changed.add(
        match.copyWith(
          decision: d.decision,
          decidedSpeciesId: d.decidedSpeciesId,
          decidedAt: d.decidedAt,
        ),
      );
    }
    if (changed.isNotEmpty) await _identifications.updateDecisions(changed);
  }
}
