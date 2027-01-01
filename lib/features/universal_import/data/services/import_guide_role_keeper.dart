import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';

/// Keeps a stored Dive Guide from gaining the Divemaster role when a dive is
/// imported again and folded into the one already in the logbook.
///
/// Diving Log's Divemaster field was imported as Dive Guide before issue
/// #6231. A fold adds up what a person holds on both copies, so everyone
/// imported back then would hold both roles for the one field. Only a dive
/// that came from such a file can hold that mistake: on any other, the Dive
/// Guide was meant, and the Divemaster is added beside it. So it is on a dive
/// whose source from such a file has been cleaned up since: nothing is left
/// that tells the two apart, and a role too many is easier to see and to
/// remove than one that is missing.
class ImportGuideRoleKeeper {
  const ImportGuideRoleKeeper(this._buddies, this._dives, this._payload);

  final BuddyRepository _buddies;
  final DiveRepository _dives;
  final ImportPayload _payload;

  /// The formats in question, as a dive's sources record them.
  static final _storedFormats = {
    ImportFormat.divingLogSqlite.name,
    ImportFormat.diveMateDdb.name,
  };

  /// Whether the payload's dive at [diveIndex] comes from a format whose
  /// Divemaster field used to be imported as Dive Guide. Any other file means
  /// both roles it names, so in a batch each dive goes by its own file.
  bool appliesTo(int diveIndex) =>
      const {'divinglog_sqlite', 'divemate_ddb'}.contains(_sourceOf(diveIndex));

  Object? _sourceOf(int diveIndex) {
    final byFile = _payload.metadata[ImportPayload.fileSourcesKey];
    if (byFile is! Map) return _payload.metadata['source'];
    final dives = _payload.entitiesOf(ImportEntityType.dives);
    if (diveIndex < 0 || diveIndex >= dives.length) return null;
    return byFile[dives[diveIndex]['_sourceFileId']];
  }

  /// The people whose roles on [targetDiveId] have to be put back after
  /// [importedDiveId] was folded into it, with those roles: a Dive Guide
  /// there whom the imported copy knows as Divemaster and nothing else, on a
  /// dive one of whose sources is a file of these formats. Read before the
  /// fold, which removes the imported copy and adds its source to the target.
  Future<Map<String, List<String>>> rolesToKeep({
    required String targetDiveId,
    required String importedDiveId,
  }) async {
    final divemasters = {
      for (final person in await _buddies.getBuddiesForDive(importedDiveId))
        if (person.roleIds case [DiveRole.diveMasterId]) person.buddy.id,
    };
    if (divemasters.isEmpty) return const {};
    // Every stored source, not the list shown, which folds the sources of one
    // recording into the first of them.
    final sources = await _dives.getSourcesForExport([
      targetDiveId,
    ], includeRawData: false);
    if (!sources.any((s) => _storedFormats.contains(s.sourceFileFormat))) {
      return const {};
    }
    return {
      for (final person in await _buddies.getBuddiesForDive(targetDiveId))
        if (divemasters.contains(person.buddy.id) &&
            person.roleIds.contains(DiveRole.diveGuideId) &&
            !person.roleIds.contains(DiveRole.diveMasterId))
          person.buddy.id: person.roleIds,
    };
  }

  /// Writes [roles], from [rolesToKeep], back onto [targetDiveId].
  Future<void> restore(
    String targetDiveId,
    Map<String, List<String>> roles,
  ) async {
    for (final MapEntry(key: buddyId, value: roleIds) in roles.entries) {
      await _buddies.addBuddyToDiveWithRoles(targetDiveId, buddyId, roleIds);
    }
  }
}
