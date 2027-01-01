import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/marine_life/domain/species_revamp_ids.dart';

/// Uploads the photo a cover now needs a cloud copy of, when it does.
typedef CoverUploadQueue = Future<void> Function(String mediaId);

/// The picture a diver chose for a species (issue #5694), through the
/// repository the species page saves with. A cover is a photo already tagged
/// with the species, and there is one per diver and species: it is changed or
/// cleared, never deleted. The crop a cover may show is the app's own, and
/// choosing a photo drops it.
class SpeciesCoverWrites extends WritableEntry {
  /// [queueUpload] is asked about each photo that becomes a cover, once the
  /// change is saved: a photo kept with no place is copied to the cloud only
  /// while it is one.
  SpeciesCoverWrites(this._r, {CoverUploadQueue? queueUpload})
    : _queueUpload = queueUpload;

  final RecordRepositories _r;
  final CoverUploadQueue? _queueUpload;

  static const _species = 'species_id';
  static const _media = 'media_id';
  static const _crop = 'identification_id';
  static const _rule =
      'a photo tagged with the species, on no dive or on one of the '
      'diver\'s own, not a video';

  @override
  String get name => 'species_covers';

  @override
  String get table => 'species_covers';

  @override
  String get note =>
      'The picture that stands for a species, one per diver and species. '
      'media_id takes $_rule. To change a cover update it; to clear it set '
      'media_id to null. Choosing a photo drops identification_id, the crop.';

  @override
  Map<String, FieldCodec> get fields => const {
    _species: FieldCodec.reference('species'),
    _media: FieldCodec.reference('media', nullable: true),
  };

  @override
  Set<String> get requiredOnCreate => const {_species, _media};

  @override
  Set<String> get createOnly => const {_species};

  /// Naming the photo a crop is from still drops the crop.
  @override
  Set<String> get effectFields => const {_media};

  /// So the confirm dialog can show the title in the diver's language.
  @override
  Set<String> get displayContext => const {_species};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['species_name'] as String?;

  @override
  UniqueClaim? uniqueKey(WriteCheck check) => switch (check.values[_species]) {
    final String species => UniqueClaim(species),
    _ => null,
  };

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) {
      return const PlanBlock(
        BlockReason.notPermitted,
        'A species cover is not deleted. To clear it, set media_id to null '
        'in an update.',
      );
    }
    final diverId = check.ownerId!;
    final speciesId =
        (check.values[_species] ?? check.document![_species])! as String;
    if (check.kind == ChangeKind.create) {
      if (check.values[_media] == null) {
        return const PlanBlock(
          BlockReason.invalidValue,
          '$_media: a new cover names its photo. A species without a cover '
          'already shows its best picture.',
        );
      }
      final id = speciesCoverId(diverId, speciesId);
      if ((await _r.speciesCovers.recordsByIds([id])).isNotEmpty) {
        return PlanBlock(
          BlockReason.duplicateRecord,
          'This species already has a cover record, $id. Update that one.',
        );
      }
    }
    final mediaId = check.values[_media] as String?;
    if (mediaId == null || await _takes(diverId, speciesId, mediaId)) {
      return null;
    }
    return PlanBlock(
      BlockReason.invalidValue,
      '$_media: $mediaId cannot stand for this species; it takes $_rule. A '
      'photo this set tags first needs its cover chosen in a change set of '
      'its own.',
    );
  }

  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async => update.values.containsKey(_media) && document[_crop] != null
      ? const SideEffects(fields: {_crop: null})
      : const SideEffects();

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final speciesId = values[_species]! as String;
    final id = speciesCoverId(diverId, speciesId);
    // Asked again here, inside the apply's transaction: a create has no
    // version for the apply to compare, and the diver may have chosen a cover
    // since the preview.
    if ((await _r.speciesCovers.recordsByIds([id])).isNotEmpty) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'This species got a cover record, $id, after the preview. Update '
        'that one.',
        details: {_species: speciesId},
      );
    }
    await _write(diverId, speciesId, values[_media]! as String);
    return id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    if (!update.values.containsKey(_media)) return;
    final cover = (await _r.speciesCovers.recordsByIds([id]))[id];
    if (cover == null) return;
    await _write(
      cover.diverId,
      cover.speciesId,
      update.values[_media] as String?,
    );
  }

  @override
  Future<void> delete(String id, String? ownerId) =>
      throw UnsupportedError('A species cover is cleared, never deleted');

  @override
  Future<void> afterApply(List<AppliedChange> changes, ApplyRun run) async {
    final queue = _queueUpload;
    if (queue == null) return;
    final covers = await _r.speciesCovers.recordsByIds([
      for (final change in changes)
        if (change.changed.contains(_media)) change.id,
    ]);
    for (final cover in covers.values) {
      final mediaId = cover.mediaId;
      if (mediaId != null && run.once(('species_cover_upload', mediaId))) {
        await queue(mediaId);
      }
    }
  }

  Future<bool> _takes(String diverId, String speciesId, String mediaId) => _r
      .speciesCovers
      .mayStandFor(diverId: diverId, speciesId: speciesId, mediaId: mediaId);

  Future<void> _write(String diverId, String speciesId, String? mediaId) async {
    if (mediaId == null) {
      return _r.speciesCovers.clearCover(
        diverId: diverId,
        speciesId: speciesId,
      );
    }
    if (!await _takes(diverId, speciesId, mediaId)) {
      // The photo lost its tag or its dive since the preview.
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        '$_media: $mediaId can no longer stand for this species; it takes '
        '$_rule.',
        details: {_species: speciesId, _media: mediaId},
      );
    }
    await _r.speciesCovers.setCover(
      diverId: diverId,
      speciesId: speciesId,
      mediaId: mediaId,
    );
  }
}
