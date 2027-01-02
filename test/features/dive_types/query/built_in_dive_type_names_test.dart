import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show normalize;
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/query/built_in_dive_type_names.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  test('finds a built-in type by its name in any app language', () {
    expect(builtInDiveTypeIdNamed('Nachttauchen'), 'night');
    expect(builtInDiveTypeIdNamed('Wracktauchen'), 'wreck');
    expect(builtInDiveTypeIdNamed('Night'), 'night');
    expect(builtInDiveTypeIdNamed('Sotto ghiaccio'), 'ice');
  });

  test('ignores case, accents and surrounding whitespace', () {
    expect(builtInDiveTypeIdNamed('  HÖHLENTAUCHEN '), 'cave');
    expect(builtInDiveTypeIdNamed('epave'), 'wreck');
  });

  test('finds a name whose letters and marks are apart', () {
    // The Japanese Boat label, written the way a Mac file system does.
    expect(builtInDiveTypeIdNamed('\u30db\u3099\u30fc\u30c8'), 'boat');
  });

  test('a name that only resembles a translation is no match', () {
    expect(builtInDiveTypeIdNamed('Nachttauchgang'), isNull);
    expect(builtInDiveTypeIdNamed('Nacht und Wrack'), isNull);
    expect(builtInDiveTypeIdNamed(''), isNull);
  });

  // The map keeps one id per name, so a translation shared by two types
  // would send dives to whichever came last.
  test('no name stands for two types, in one language or across them', () {
    final ids = <String, Set<String>>{};
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final id in kBuiltInDiveTypeIds) {
        (ids[normalize(builtInDiveTypeName(l10n, id)!)] ??= {}).add(id);
      }
    }
    expect({
      for (final entry in ids.entries)
        if (entry.value.length > 1) entry.key: entry.value,
    }, isEmpty);
  });
}
