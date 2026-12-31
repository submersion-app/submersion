import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/blank_text.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';

/// Finds the species an imported sighting names, creating it only when no
/// existing row fits (issue #3033).
///
/// The scientific name is tried first because it is the same in every
/// language: a French "Pieuvre commune" with *Octopus vulgaris* attaches to
/// the built-in Common Octopus instead of minting a twin. The common name is
/// the fallback, and it never crosses a conflicting scientific name, since
/// two rows called "Octopus" with different binomials are different animals.
///
/// A group (issue #5692) has no scientific name, so an import that gives one
/// never matches a group. A file that says what an entry is, group or
/// species, only matches an entry of that kind; one that does not say may
/// fall back to a group by name.
///
/// A matched species is never modified; the import only links to it.
class ImportedSpeciesResolver {
  ImportedSpeciesResolver(this._repository);

  final SpeciesRepository _repository;

  Future<Species> resolve({
    required String commonName,
    String? scientificName,
    SpeciesCategory? category,
    String? taxonomyClass,
    String? description,
    bool? isGroup,
  }) async {
    final name = commonName.trim();
    final scientific = isGroup == true ? null : trimmedOrNull(scientificName);

    if (scientific != null) {
      final match = await _repository.findSpeciesByScientificName(scientific);
      if (match != null) return match;
    }

    final namesakes = await _repository.findSpeciesByCommonName(name);
    for (final candidate in namesakes) {
      if (isGroup != null && candidate.isGroup != isGroup) continue;
      if (candidate.isGroup && scientific != null) continue;
      if (_compatible(candidate.scientificName, scientific)) return candidate;
    }

    return _repository.createSpecies(
      commonName: name,
      scientificName: scientific,
      category: category ?? SpeciesCategory.other,
      taxonomyClass: trimmedOrNull(taxonomyClass),
      description: trimmedOrNull(description),
      isGroup: isGroup ?? false,
    );
  }

  /// Two scientific names conflict only when both are present and differ.
  static bool _compatible(String? existing, String? incoming) {
    final a = trimmedOrNull(existing)?.toLowerCase();
    final b = incoming?.toLowerCase();
    return a == null || b == null || a == b;
  }
}
