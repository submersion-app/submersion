import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';

/// Renames the diver's species that species identification created in
/// English before the pack had names (issue #5448) to the name for the
/// app's language.
///
/// Only a species of the diver's own whose scientific name is a candidate's
/// outside the catalogue, and whose name is still that candidate's English
/// name exactly, is renamed: one the diver renamed is theirs and stays.
/// The rename only ever goes from the English name to another, so two
/// devices in different languages cannot keep renaming each other's
/// species through sync, and a second run renames nothing.
class PackSpeciesRenamer {
  PackSpeciesRenamer({required SpeciesRepository species}) : _species = species;

  final SpeciesRepository _species;

  /// Renames each such species to its name in [languageCode] in [names];
  /// returns how many it renamed.
  Future<int> rename({
    required List<PackCandidate> candidates,
    required PackNames names,
    required String languageCode,
  }) async {
    final byScientificName = <String, PackCandidate>{
      for (final candidate in candidates)
        if (candidate.catalogId == null &&
            names.nameFor(candidate.gbifKey, languageCode) != null)
          _key(candidate.scientificName): candidate,
    };
    if (byScientificName.isEmpty) return 0;
    // The app's work, not the diver's: one automatic operation in the
    // change log, never a manual edit per species.
    return ChangeLogScope.automatic(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.marineLifeId,
      body: () =>
          _oneNotice(() => _rename(byScientificName, names, languageCode)),
    );
  }

  /// [pass] with one sync notice for all it renames, not one per species;
  /// sent too when it fails after renaming some, whose rows are written.
  static Future<int> _oneNotice(Future<int> Function() pass) async {
    try {
      return await SyncEventBus.holdNotices(pass);
    } on Object {
      SyncEventBus.notifyLocalChange();
      rethrow;
    }
  }

  Future<int> _rename(
    Map<String, PackCandidate> byScientificName,
    PackNames names,
    String languageCode,
  ) async {
    var renamed = 0;
    for (final species in await _species.getAllSpecies()) {
      final scientificName = species.scientificName;
      if (species.isBuiltIn || scientificName == null) continue;
      final candidate = byScientificName[_key(scientificName)];
      if (candidate == null || species.commonName != candidate.commonName) {
        continue;
      }
      // One conditional write of the name alone: a species renamed, or
      // given another scientific name, since the list was read is left,
      // and no other field it holds is touched.
      final name = names.nameFor(candidate.gbifKey, languageCode)!;
      if (await _species.renameIfStill(
        species.id,
        from: candidate.commonName,
        scientificName: scientificName,
        to: name,
      )) {
        renamed++;
      }
    }
    return renamed;
  }

  /// Scientific names compare as `findSpeciesByScientificName` compares
  /// them: trimmed, case ignored.
  static String _key(String scientificName) =>
      scientificName.trim().toLowerCase();
}
