import 'package:flutter/widgets.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_description_lookup.dart';
import 'package:submersion/features/marine_life/presentation/species_ids.dart';
import 'package:submersion/features/marine_life/presentation/species_name_lookup.dart';
import 'package:submersion/features/marine_life/presentation/species_scientific_names.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Display-time localization for species, following the pattern
/// `dive_type_display.dart` set for seeded built-in reference data.
///
/// Nothing here touches what is stored: the `species` table keeps its English
/// `common_name` and `description`, which is what sync and UDDF export carry.
///
/// A diver can edit a built-in species, so a translation applies only while a
/// field still holds the catalog's English text (the rule `connection_labels`
/// uses for dive types). Once a field differs, it is the diver's text and
/// renders as stored in every locale (issue #3669). Each field is judged on
/// its own, so renaming a species leaves its description translated.

extension SpeciesCategoryDisplay on SpeciesCategory {
  /// Localized label for this category.
  ///
  /// `SpeciesCategory.displayName` is a hardcoded English literal baked into
  /// the enum, so every filter chip, dropdown and section header rendered it
  /// in English under a translated locale. The `enum_speciesCategory_*` keys
  /// already ship translated in every locale.
  String localizedName(AppLocalizations l10n) => switch (this) {
    SpeciesCategory.fish => l10n.enum_speciesCategory_fish,
    SpeciesCategory.shark => l10n.enum_speciesCategory_shark,
    SpeciesCategory.ray => l10n.enum_speciesCategory_ray,
    SpeciesCategory.mammal => l10n.enum_speciesCategory_mammal,
    SpeciesCategory.turtle => l10n.enum_speciesCategory_turtle,
    SpeciesCategory.invertebrate => l10n.enum_speciesCategory_invertebrate,
    SpeciesCategory.coral => l10n.enum_speciesCategory_coral,
    SpeciesCategory.plant => l10n.enum_speciesCategory_plant,
    SpeciesCategory.other => l10n.enum_speciesCategory_other,
  };
}

final AppLocalizations _english = lookupAppLocalizations(const Locale('en'));

/// Whether [stored] still holds [catalog], the catalog's English text for the
/// field. False when there is no catalog text (a custom or unknown id).
bool _isCatalogText(String? stored, String? catalog) =>
    catalog != null && stored == catalog;

extension SpeciesDisplay on Species {
  /// Localized common name for an unedited built-in species; the stored name
  /// for a renamed or custom one.
  ///
  /// The [isBuiltIn] guard matters: a diver's own species must render the
  /// text they typed, never a translation.
  String localizedCommonName(AppLocalizations l10n) =>
      isBuiltIn ? localizedSpeciesName(l10n, id, commonName) : commonName;

  /// Localized description for an unedited built-in species; the stored
  /// description for an edited or custom one. Null when the row has no
  /// description at all, including a built-in whose description was cleared.
  String? localizedDescription(AppLocalizations l10n) =>
      isBuiltIn &&
          _isCatalogText(description, builtInSpeciesDescription(_english, id))
      ? (builtInSpeciesDescription(l10n, id) ?? description)
      : description;
}

/// Localized name for a species reachable only by id and denormalized name.
///
/// Sightings, expected-species entries and site summaries all carry a copy of
/// the species name rather than the [Species] row, so there is no `isBuiltIn`
/// flag to consult. Resolving on the id is safe anyway: custom species are
/// created with a UUID v4 (`SpeciesRepository.createSpecies`), which can never
/// match an `sp_` seed slug, so a custom row always falls through to
/// [storedName]. Every caller reads [storedName] from a live join on the
/// `species` row, so a renamed built-in arrives here with the diver's name.
String localizedSpeciesName(
  AppLocalizations l10n,
  String id,
  String storedName,
) => _isCatalogText(storedName, builtInSpeciesName(_english, id))
    ? (builtInSpeciesName(l10n, id) ?? storedName)
    : storedName;

/// [species] in the order a list shows them: by the name on screen within
/// each run of one category, its groups of animals first (issue #5692) so a
/// diver unsure of the species finds them at once.
///
/// The repository orders built-ins by their stored English name, so once the
/// names render translated a German list read as no order at all ("Walhai"
/// filed under W for "Whale Shark", issue #656). The source's category runs
/// keep their order, so pass a list the repository grouped by category, or
/// one category's rows.
List<Species> speciesInDisplayOrder(
  Iterable<Species> species,
  AppLocalizations l10n,
) => groupsFirst(
  sortedByText(
    species,
    (s) => s.localizedCommonName(l10n),
    groupOf: (s) => s.category,
  ),
  isGroup: (s) => s.isGroup,
  runOf: (s) => s.category,
);

/// [items] that name a species by id and stored name (sightings, expected
/// species, site summaries) re-sorted by the localized name.
///
/// When [groupOf] is given, only runs of consecutive items with an equal key
/// are re-sorted, so a leading ORDER BY term (category, sighting count) keeps
/// its order. The sort is stable.
List<T> inSpeciesNameOrder<T>(
  Iterable<T> items,
  AppLocalizations l10n, {
  required String Function(T item) idOf,
  required String Function(T item) nameOf,
  Object? Function(T item)? groupOf,
}) => sortedByText(
  items,
  (item) => localizedSpeciesName(l10n, idOf(item), nameOf(item)),
  groupOf: groupOf,
);

/// [groupsLast] the other way round, for a list to pick from.
List<T> groupsFirst<T>(
  Iterable<T> items, {
  required bool Function(T item) isGroup,
  Object? Function(T item)? runOf,
}) => groupsLast(items, isGroup: (item) => !isGroup(item), runOf: runOf);

/// [items] with the groups of animals after the species (issue #5692), each
/// side in the order it came. With [runOf], within each run of consecutive
/// items of an equal key, so a list by dive or category stays one.
List<T> groupsLast<T>(
  Iterable<T> items, {
  required bool Function(T item) isGroup,
  Object? Function(T item)? runOf,
}) {
  final result = <T>[];
  var groups = <T>[];
  Object? run;
  for (final item in items) {
    final itemRun = runOf?.call(item);
    if (itemRun != run) {
      result.addAll(groups);
      groups = [];
      run = itemRun;
    }
    (isGroup(item) ? groups : result).add(item);
  }
  return result..addAll(groups);
}

/// [sightings] re-sorted by the localized species name within each run of
/// one dive and one category, the runs the repository reads them in, with a
/// dive's groups after all of its species (issue #5692).
List<Sighting> sightingsInDisplayOrder(
  Iterable<Sighting> sightings,
  AppLocalizations l10n,
) => groupsLast(
  inSpeciesNameOrder(
    sightings,
    l10n,
    idOf: (s) => s.speciesId,
    nameOf: (s) => s.speciesName,
    groupOf: (s) => (s.diveId, s.speciesCategory),
  ),
  isGroup: (s) => s.isGroup,
  runOf: (s) => s.diveId,
);

/// A site's expected species by category, then by the localized name, each
/// category's groups after its species (issue #5692).
///
/// Categories order by their stored name, as the repository's
/// `ORDER BY category` does, so a list it read keeps its order. An editor
/// appends what the diver picks, which can split one category in two runs;
/// gathering the categories first keeps that list in order too.
List<SiteSpeciesEntry> expectedSpeciesInDisplayOrder(
  Iterable<SiteSpeciesEntry> entries,
  AppLocalizations l10n,
) {
  // A stable sort, so each category keeps the order it came in.
  final byCategory = sortedByText(entries, (e) => e.category.name);
  return groupsLast(
    inSpeciesNameOrder(
      byCategory,
      l10n,
      idOf: (e) => e.speciesId,
      nameOf: (e) => e.speciesName,
      groupOf: (e) => e.category,
    ),
    isGroup: (e) => e.isGroup,
    runOf: (e) => e.category,
  );
}

/// The catalog ids behind each English catalog name. A name can belong to
/// more than one row (two seed rows share "Spotted Wobbegong").
final Map<String, List<String>> _catalogIdsByEnglishName = () {
  final byName = <String, List<String>>{};
  for (final id in kBuiltInSpeciesIds) {
    final name = builtInSpeciesName(_english, id);
    if (name != null) (byName[name] ??= []).add(id);
  }
  return Map<String, List<String>>.unmodifiable(byName);
}();

/// Localized name for a species known only by its stored names.
///
/// A shared site library document lists expected species by the names the
/// author's device stored, with no catalog id, and a built-in is stored under
/// its English catalog name. A custom species can carry that same English
/// name, so the entry counts as the catalog row only when its scientific name
/// matches that row's too (compared ignoring case and surrounding space, as
/// the document bridge matches them). Only then is it translated (issue
/// #4339). A group has no scientific name, so an entry the document marks as
/// one ([isGroup]) counts as the built-in group of its name (issue #5692).
/// Anything else, including any other entry with no scientific name, is the
/// author's own text and is returned as given, as is a name whose matching
/// rows would translate differently.
String localizedCatalogSpeciesName(
  AppLocalizations l10n,
  String storedName, {
  required String? scientificName,
  bool isGroup = false,
}) {
  // Null for a group, as the catalog's scientific names are for its groups.
  final wanted = isGroup ? null : scientificName?.trim().toLowerCase();
  if (!isGroup && (wanted == null || wanted.isEmpty)) return storedName;
  final ids = [
    for (final id in _catalogIdsByEnglishName[storedName] ?? const <String>[])
      if (kBuiltInSpeciesScientificNames[id]?.toLowerCase() == wanted) id,
  ];
  if (ids.isEmpty) return storedName;
  final names = {for (final id in ids) builtInSpeciesName(l10n, id)};
  return names.length == 1 ? (names.single ?? storedName) : storedName;
}

/// Repository search hits plus catalog rows whose *localized* name matches.
///
/// `SpeciesRepository.searchSpecies` matches `common_name`,
/// `scientific_name` and `taxonomy_class`, and the first of those stays
/// English for every built-in species. Once the list renders translated names
/// a German diver searching "Walhai" would otherwise get an empty result --
/// and, in the dive-log picker, an offer to create a duplicate custom
/// species. Folding the localized matches in keeps search consistent with
/// what is on screen.
///
/// Ordered by category, groups first, then localized name so the grouped sections keep the
/// shape `searchSpecies` produced (`ORDER BY category, common_name`).
List<Species> withLocalizedSpeciesMatches({
  required List<Species> results,
  required List<Species> catalog,
  required String query,
  required AppLocalizations l10n,
}) {
  final needle = foldForSearch(query.trim());
  if (needle.isEmpty) return results;

  final seen = results.map((s) => s.id).toSet();
  final merged = [
    ...results,
    ...catalog.where(
      (s) =>
          !seen.contains(s.id) &&
          foldForSearch(s.localizedCommonName(l10n)).contains(needle),
    ),
  ];
  merged.sort((a, b) {
    final byCategory = a.category.index.compareTo(b.category.index);
    if (byCategory != 0) return byCategory;
    if (a.isGroup != b.isGroup) return a.isGroup ? -1 : 1;
    return compareTextForSort(
      a.localizedCommonName(l10n),
      b.localizedCommonName(l10n),
    );
  });
  return merged;
}
