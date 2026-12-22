import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';

/// Turns a suggested candidate into the species to tag (issue #4668), in
/// the order the species picker uses when it creates one: the built-in
/// catalogue species; else one already in the catalogue with the same
/// scientific name; else a new species of the diver's own.
class SuggestionAcceptor {
  SuggestionAcceptor({
    required SpeciesRepository species,
    Future<String> Function(PackCandidate candidate)? nameFor,
  }) : _species = species,
       _nameFor = nameFor ?? _englishName;

  final SpeciesRepository _species;

  /// The name a species created for a candidate gets: the app's language's
  /// when the pack has one (issue #5448), else the English name.
  final Future<String> Function(PackCandidate candidate) _nameFor;

  static Future<String> _englishName(PackCandidate candidate) async =>
      candidate.commonName;

  Future<Species> resolve(PackCandidate candidate) async =>
      (await resolveWithOrigin(candidate)).species;

  /// [resolve], saying whether the species was created for it (issue
  /// #4727): a tag the app applies records that, so rejecting the tag can
  /// take the species too.
  ///
  /// [mayCreate], asked just before a species would be created, can refuse
  /// it (another logbook opened meanwhile): it then throws a [StateError]
  /// and creates nothing.
  Future<({Species species, bool created})> resolveWithOrigin(
    PackCandidate candidate, {
    bool Function()? mayCreate,
  }) async {
    // Named first: nothing may be awaited between looking for the species
    // and creating it, or a species another accept made meanwhile would be
    // made twice; nor between the guard and the create, or a logbook opened
    // meanwhile would receive the species.
    final name = await _nameFor(candidate);
    final found = await existing(candidate);
    if (found != null) return (species: found, created: false);
    if (mayCreate != null && !mayCreate()) {
      throw StateError('Not creating ${candidate.scientificName} now');
    }
    final created = await _species.createSpecies(
      commonName: name,
      scientificName: candidate.scientificName,
      category: candidate.category,
    );
    return (species: created, created: true);
  }

  /// The species [candidate] already is in the logbook, as [resolve] finds
  /// it, without creating one: the built-in catalogue species while its row
  /// is there, else one with the same scientific name. Null for neither.
  Future<Species?> existing(PackCandidate candidate) async {
    final catalogId = candidate.catalogId;
    if (catalogId != null) {
      final builtIn = await _species.getSpeciesById(catalogId);
      if (builtIn != null) return builtIn;
    }
    return _species.findSpeciesByScientificName(candidate.scientificName);
  }
}
