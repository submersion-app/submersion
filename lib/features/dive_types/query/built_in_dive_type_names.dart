import 'package:submersion/core/text/compose_marks.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show normalize;
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Every built-in dive type's translated name, across all of the app's
/// languages, mapped to its slug id.
///
/// All languages rather than the active one, as the dive search does (issue
/// #2884): a logbook need not be in the language the app is set to. Short
/// names stay out, since an abbreviation says too little to match on.
final Map<String, String> _idsByTranslatedName = Map.unmodifiable({
  for (final locale in AppLocalizations.supportedLocales)
    for (final id in kBuiltInDiveTypeIds)
      if (builtInDiveTypeName(lookupAppLocalizations(locale), id)
          case final name?)
        _keyOf(name): id,
});

String _keyOf(String name) => normalize(composeMarks(name));

/// The id of the built-in dive type the app shows as [name] in any of its
/// languages, ignoring case, accents, surrounding whitespace and whether a
/// letter and its mark are one character or two, or null (issue #6232).
String? builtInDiveTypeIdNamed(String name) =>
    _idsByTranslatedName[_keyOf(name)];
