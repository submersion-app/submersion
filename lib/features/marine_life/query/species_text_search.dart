import 'package:flutter/widgets.dart' show Locale;
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/features/marine_life/presentation/species_description_lookup.dart';
import 'package:submersion/features/marine_life/presentation/species_ids.dart';
import 'package:submersion/features/marine_life/presentation/species_name_lookup.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Every built-in species' translated common names, folded, across all
/// of the app's languages, keyed on the seed id.
///
/// Built-in species are stored with English names, so a LIKE over
/// `species.common_name` cannot find "Walhai". Matching every language, not
/// just the active one, keeps the compiler locale-free and gives a saved
/// search the same species on every device, as dive types do (issue #2884).
final Map<String, List<String>> _builtInNames = _namesByLanguage([
  for (final locale in AppLocalizations.supportedLocales)
    lookupAppLocalizations(locale),
]);

Map<String, List<String>> _namesByLanguage(List<AppLocalizations> languages) =>
    Map.unmodifiable({
      for (final id in kBuiltInSpeciesIds)
        id: List<String>.unmodifiable({
          for (final l10n in languages)
            if (builtInSpeciesName(l10n, id) case final name?)
              foldForSearch(name),
        }),
    });

/// The built-in species ids whose translated name, in any app language,
/// contains [term], ignoring case, accents (#4498) and surrounding
/// whitespace.
Set<String> builtInSpeciesIdsMatching(String term) {
  final needle = foldForSearch(term.trim());
  if (needle.isEmpty) return const {};
  return {
    for (final MapEntry(key: id, value: names) in _builtInNames.entries)
      if (names.any((n) => n.contains(needle))) id,
  };
}

/// A built-in species [builtInSpeciesIdsMatching] finds. A custom species has
/// a UUID id, so it can never be one of the values.
const kSpeciesTranslatedTextSearch = TextSearchExpansion(
  sql: '{r}.id IN ({values})',
  values: builtInSpeciesIdsMatching,
);

/// Every built-in species' translated names and descriptions as written, in
/// each app language but English, keyed on the seed id. English is the
/// stored text, which the column itself matches.
final List<AppLocalizations> _translations = [
  for (final locale in AppLocalizations.supportedLocales)
    if (locale.languageCode != 'en') lookupAppLocalizations(locale),
];

final Map<String, List<String>> _translatedNames = _textsById(
  builtInSpeciesName,
);

final Map<String, List<String>> _translatedDescriptions = _textsById(
  builtInSpeciesDescription,
);

Map<String, List<String>> _textsById(
  String? Function(AppLocalizations l10n, String id) textOf,
) => Map.unmodifiable({
  for (final id in kBuiltInSpeciesIds)
    id: List<String>.unmodifiable({
      for (final l10n in _translations) ?textOf(l10n, id),
    }),
});

/// The ids in [textsById] with a text matching [typed]: equal to it ignoring
/// case when [whole], as `=` compares the column, else containing it
/// ignoring case and accents, as `contains` does.
Set<String> _idsMatching(
  Map<String, List<String>> textsById,
  String typed, {
  required bool whole,
}) {
  if (typed.trim().isEmpty) return const {};
  final bool Function(String text) hit;
  if (whole) {
    final wanted = typed.toLowerCase();
    hit = (text) => text.toLowerCase() == wanted;
  } else {
    final needle = foldForSearch(typed);
    hit = (text) => foldForSearch(text).contains(needle);
  }
  return {
    for (final MapEntry(key: id, value: texts) in textsById.entries)
      if (texts.any(hit)) id,
  };
}

/// Separates a catalog id from the catalog's English text in a value of
/// [kSpeciesTranslatedName] and [kSpeciesTranslatedDescription]; SQL writes
/// it as `char(31)`. Neither an id nor catalog text holds it.
const _unitSeparator = '\u001f';

final AppLocalizations _english = lookupAppLocalizations(const Locale('en'));

/// [_idsMatching] as `id` + separator + the catalog's English text, which
/// a row holds while the diver has not edited that field. A renamed built-in
/// is the diver's own text in every language (#3669), so it must not match
/// the catalog's translation.
Iterable<String> _unedited(
  Set<String> ids,
  String? Function(AppLocalizations l10n, String id) textOf,
) => [
  for (final id in ids)
    if (textOf(_english, id) case final english?) '$id$_unitSeparator$english',
];

/// A name condition also matches a built-in species by its translated name
/// in any app language (issue #656), so a saved search finds the same
/// species on every device. A custom species has a UUID id, so it can never
/// be one of the values.
final kSpeciesTranslatedName = TranslatedTextMatch(
  sql: "({r}.id || char(31) || {r}.common_name) IN ({values})",
  values: (text, {required whole}) => _unedited(
    _idsMatching(_translatedNames, text, whole: whole),
    builtInSpeciesName,
  ),
);

/// [kSpeciesTranslatedName] for the description. A built-in whose
/// description was cleared holds NULL, which matches nothing.
final kSpeciesTranslatedDescription = TranslatedTextMatch(
  sql: "({r}.id || char(31) || {r}.description) IN ({values})",
  values: (text, {required whole}) => _unedited(
    _idsMatching(_translatedDescriptions, text, whole: whole),
    builtInSpeciesDescription,
  ),
);
