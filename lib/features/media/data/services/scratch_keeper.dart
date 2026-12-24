import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/scratch/scratch_session.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/species_id/data/repositories/identification_crop_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';

final _log = LoggerService.forClass(ScratchKeeper);

/// A file kept from the Identify viewer could not be read any more: it was
/// moved or deleted since it was opened.
class ScratchFileGone implements Exception {
  const ScratchFileGone(this.name);

  final String name;

  @override
  String toString() => 'ScratchFileGone($name)';
}

/// A file kept from the Identify viewer is a photo library asset the dive
/// already links, so keeping it would link it twice (issue #5400).
class ScratchAlreadyLinked implements Exception {
  const ScratchAlreadyLinked(this.name);

  final String name;

  @override
  String toString() => 'ScratchAlreadyLinked($name)';
}

/// What a keep did: the new row's id per scratch id kept, and why each of
/// the rest failed.
class KeepResult {
  const KeepResult({required this.keptIds, required this.failures});

  final Map<String, String> keptIds;
  final Map<String, Object> failures;
}

/// Keeps files from the Identify viewer in the diver's logbook (issue
/// #5122): the row, with the place chosen, then what the session found on
/// it (the run, its identifications with the diver's decisions, their
/// embeddings and crops), the species it uses that the logbook lacks, and
/// the species the diver tagged.
class ScratchKeeper {
  ScratchKeeper({
    required ScratchSession session,
    required MediaRepository media,
    required MediaIdentificationRepository identifications,
    required IdentificationEmbeddingRepository embeddings,
    required IdentificationCropStore crops,
    required SpeciesRepository species,
    required SpeciesTaggingService tagging,
    required Future<MediaItem> Function(MediaItem scratchItem) linkFile,
    Future<void> Function(MediaItem kept)? afterKeep,
    void Function(String mediaId)? onMediaCreated,
    Future<Set<String>> Function(String diveId)? galleryIdsOnDive,
  }) : _session = session,
       _galleryIdsOnDive = galleryIdsOnDive,
       _onMediaCreated = onMediaCreated,
       _media = media,
       _identifications = identifications,
       _embeddings = embeddings,
       _crops = crops,
       _species = species,
       _tagging = tagging,
       _linkFile = linkFile,
       _afterKeep = afterKeep,
       _scratchIdentifications = MediaIdentificationRepository(
         database: session.logbook,
       ),
       _scratchEmbeddings = IdentificationEmbeddingRepository(
         database: session.cache,
       ),
       _scratchSpecies = SpeciesRepository(database: session.logbook);

  final ScratchSession _session;
  final MediaRepository _media;
  final MediaIdentificationRepository _identifications;
  final IdentificationEmbeddingRepository _embeddings;
  final IdentificationCropStore _crops;
  final SpeciesRepository _species;
  final SpeciesTaggingService _tagging;
  final Future<MediaItem> Function(MediaItem scratchItem) _linkFile;
  final Future<void> Function(MediaItem kept)? _afterKeep;

  /// Told each kept row's id, as an import tells it: the media store
  /// queues the file for upload.
  final void Function(String mediaId)? _onMediaCreated;

  /// The library assets a dive already links, as this device knows them.
  /// Null reads the ids the dive's rows store.
  final Future<Set<String>> Function(String diveId)? _galleryIdsOnDive;
  final MediaIdentificationRepository _scratchIdentifications;
  final IdentificationEmbeddingRepository _scratchEmbeddings;
  final SpeciesRepository _scratchSpecies;

  late final IdentificationCropStore _scratchCrops = IdentificationCropStore(
    supportPath: () async => _session.cropRoot.path,
    table: IdentificationCropRepository(database: _session.logbook),
  );

  /// Keeps each of [scratchIds] at [target] with the species in [tags]. One
  /// failing (its file gone, say) never stops the rest.
  Future<KeepResult> keep(
    List<String> scratchIds,
    MediaAttachTarget target,
    Map<String, List<SpeciesTagChip>> tags,
  ) async {
    final kept = <String, String>{};
    final failures = <String, Object>{};
    // Read once for the whole keep, and added to as files are kept, so two
    // of one asset in the same keep make one row.
    final onDive = switch (target) {
      DiveAttachTarget(:final diveId) => _DiveGalleryIds(
        () => _readGalleryIds(diveId),
      ),
      _ => null,
    };
    for (final id in scratchIds) {
      final item = _session.items.where((i) => i.id == id).firstOrNull;
      if (item == null || _session.isKept(id)) continue;
      try {
        kept[id] = await _keepOne(item, target, tags[id] ?? const [], onDive);
        _session.markKept(id);
      } catch (error, stackTrace) {
        _log.error('Could not keep $id', error: error, stackTrace: stackTrace);
        failures[id] = error;
      }
    }
    return KeepResult(keptIds: kept, failures: failures);
  }

  /// The library assets [diveId] already links: the Gallery tab and the
  /// Files tab leave those out, and so does Keep. Empty when they cannot be
  /// read, as in the Files tab: that only lets a duplicate through, where a
  /// failure would stop every file in the keep.
  Future<Set<String>> _readGalleryIds(String diveId) async {
    try {
      return await _galleryIdsOnDive?.call(diveId) ??
          {
            for (final row in await _media.getGalleryLinksForDive(diveId))
              ?row.platformAssetId,
          };
    } on Object catch (error, stackTrace) {
      _log.warning(
        'Could not read the photos dive $diveId links',
        error: error,
        stackTrace: stackTrace,
      );
      return const {};
    }
  }

  Future<String> _keepOne(
    MediaItem item,
    MediaAttachTarget target,
    List<SpeciesTagChip> tags,
    _DiveGalleryIds? onDive,
  ) async {
    final linked = await _linkFile(item);
    final assetId = linked.platformAssetId;
    if (assetId != null && onDive != null && await onDive.contains(assetId)) {
      throw ScratchAlreadyLinked(linked.originalFilename ?? linked.id);
    }
    final id = const Uuid().v4();
    final MediaItem saved;
    try {
      // One logbook transaction: half a keep is worse than none, so a keep
      // that fails part way leaves no row, result, species or tag, nothing
      // marked for sync, and a retry makes a single row.
      saved = await DatabaseService.instance.database.transaction(() async {
        final row = await _media.createMedia(
          linked.copyWith(
            id: id,
            diveId: switch (target) {
              DiveAttachTarget(:final diveId) => diveId,
              _ => null,
            },
            siteId: switch (target) {
              SiteAttachTarget(:final siteId) => siteId,
              _ => null,
            },
            tripId: switch (target) {
              TripAttachTarget(:final tripId) => tripId,
              _ => null,
            },
            retainInLibrary: target is UnplacedAttachTarget,
          ),
        );
        await _copyFindings(item, row, tags);
        return row;
      });
    } catch (_) {
      await _undoOutsideLogbook(item, id);
      rethrow;
    }
    if (assetId != null) onDive?.add(assetId);
    _onMediaCreated?.call(saved.id);
    // The file is kept: an error from what follows a keep (auto-apply) is
    // logged, never turned into a failed keep.
    try {
      await _afterKeep?.call(saved);
    } catch (error, stackTrace) {
      _log.error(
        'Could not finish keeping ${item.id}',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return saved.id;
  }

  /// What a failed keep of [item] as [id] left outside the logbook, which
  /// its transaction cannot roll back: crop files and embeddings.
  Future<void> _undoOutsideLogbook(MediaItem item, String id) async {
    try {
      await _crops.deleteMedia([id], publish: false);
      final rows = await _scratchIdentifications.forMedia(item.id);
      if (rows.isNotEmpty) {
        await _embeddings.delete([for (final row in rows) row.id]);
      }
    } catch (error, stackTrace) {
      _log.error(
        'Could not undo a failed keep of ${item.id}',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// What the session found on [item], and the species tagged, onto
  /// [saved].
  Future<void> _copyFindings(
    MediaItem item,
    MediaItem saved,
    List<SpeciesTagChip> tags,
  ) async {
    final run = await _scratchIdentifications.runFor(item.id);
    final rows = await _scratchIdentifications.forMedia(item.id);
    await _ensureSpecies({
      for (final chip in tags) chip.speciesId,
      for (final row in rows) ?row.decidedSpeciesId,
    });
    if (run != null) {
      await _identifications.storeRun(
        run.copyWith(mediaId: saved.id),
        insert: [for (final row in rows) row.copyWith(mediaId: saved.id)],
        deleteIds: const [],
      );
      final embeddings = await _scratchEmbeddings.get([
        for (final row in rows) row.id,
      ], classifierId: run.classifierId);
      if (embeddings.isNotEmpty) {
        await _embeddings.put(embeddings, classifierId: run.classifierId);
      }
    }
    for (final row in rows) {
      final crop = await _scratchCrops.read(item.id, row.id);
      final bytes = switch (crop) {
        CropBytes(:final bytes) => bytes,
        CropFile(:final file) => await file.readAsBytes(),
        null => null,
      };
      if (bytes == null) continue;
      await _crops.write(saved.id, row.id, bytes, named: crop is CropBytes);
    }
    for (final chip in tags) {
      await _tagging.tagPhoto(mediaId: saved.id, speciesId: chip.speciesId);
    }
  }

  /// Creates in the logbook each of [ids] that only the session has: a
  /// species the diver accepted that the catalogue lacked. Same id, so the
  /// tags and decisions copied across point at it.
  Future<void> _ensureSpecies(Set<String> ids) async {
    for (final id in ids) {
      if (await _species.getSpeciesById(id) != null) continue;
      final found = await _scratchSpecies.getSpeciesById(id);
      if (found == null) continue;
      await _species.createSpecies(
        id: found.id,
        commonName: found.commonName,
        scientificName: found.scientificName,
        category: found.category,
        taxonomyClass: found.taxonomyClass,
        description: found.description,
        isGroup: found.isGroup,
      );
    }
  }
}

/// The library assets one dive links, for the length of one keep: read on
/// first use, then added to as files are kept onto it.
class _DiveGalleryIds {
  _DiveGalleryIds(this._read);

  final Future<Set<String>> Function() _read;
  Future<Set<String>>? _ids;

  Future<bool> contains(String assetId) async =>
      (await (_ids ??= _read().then((ids) => {...ids}))).contains(assetId);

  /// Called once [assetId] is kept on the dive, after [contains] read the
  /// dive's links.
  void add(String assetId) {
    final ids = _ids;
    if (ids != null) _ids = ids.then((set) => {...set, assetId});
  }
}
