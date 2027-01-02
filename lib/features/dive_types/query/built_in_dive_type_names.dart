import 'dart:ui' show Locale;

import 'package:submersion/core/text/compose_marks.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show normalize;
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Each built-in dive type's name in one language, as [_keyOf] writes it,
/// mapped to its slug id. Short names stay out, since an abbreviation says
/// too little to match on.
Map<String, String> _idsByNameIn(Locale locale) => {
  for (final id in kBuiltInDiveTypeIds)
    if (builtInDiveTypeName(lookupAppLocalizations(locale), id)
        case final name?)
      _keyOf(name): id,
};

/// Every built-in dive type's translated name, across all of the app's
/// languages, mapped to its slug id.
///
/// All languages rather than the active one, as the dive search does (issue
/// #2884): a logbook need not be in the language the app is set to.
final Map<String, String> _idsByTranslatedName = Map.unmodifiable({
  for (final locale in AppLocalizations.supportedLocales)
    ..._idsByNameIn(locale),
});

/// Translated names that are also English words with another meaning: in an
/// English logbook "Technique" is skills practice, not the French name of
/// Technical.
const _alsoEnglish = {'technique', 'formation'};

/// For each language with a name in [_alsoEnglish], all of its names that are
/// not English ones too.
final List<Set<String>> _namesBesideEnglish = [
  for (final locale in AppLocalizations.supportedLocales)
    if (_idsByNameIn(locale).keys.toSet() case final names
        when names.any(_alsoEnglish.contains))
      names.difference(_idsByNameIn(const Locale('en')).keys.toSet()),
];

String _keyOf(String name) => normalize(composeMarks(name));

/// The id of the built-in dive type the app shows as [name] in any of its
/// languages, ignoring case, accents, surrounding whitespace and whether a
/// letter and its mark are one character or two, or null (issue #6232).
String? builtInDiveTypeIdNamed(String name) =>
    _idsByTranslatedName[_keyOf(name)];

/// [builtInDiveTypeIdNamed] for a dive type of a file whose types are called
/// [fileNames]. A name that is an English word too counts only when another
/// type of the file has a name in the same language.
String? builtInDiveTypeIdInFile(String name, Iterable<String> fileNames) {
  final key = _keyOf(name);
  if (_alsoEnglish.contains(key)) {
    final others = fileNames.map(_keyOf).toSet().difference(_alsoEnglish);
    final sameLanguage = _namesBesideEnglish.any(
      (names) => names.contains(key) && names.any(others.contains),
    );
    if (!sameLanguage) return null;
  }
  return _idsByTranslatedName[key];
}
