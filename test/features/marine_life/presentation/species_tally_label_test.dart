import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/presentation/species_tally_label.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issue #5692: one line that sums up a list of species and groups.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  test('both are named', () {
    expect(speciesTallyLabel(en, species: 3, groups: 1), '3 species, 1 group');
    expect(speciesTallyLabel(en, species: 1, groups: 2), '1 species, 2 groups');
  });

  test('groups only reads 1 group', () {
    expect(speciesTallyLabel(en, species: 0, groups: 1), '1 group');
  });

  test('species only reads as before', () {
    expect(speciesTallyLabel(en, species: 1, groups: 0), '1 species');
  });

  test('every language names both numbers', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final label = speciesTallyLabel(
        lookupAppLocalizations(locale),
        species: 23,
        groups: 45,
      );
      expect(label, allOf(contains('23'), contains('45')), reason: '$locale');
    }
  });
}
