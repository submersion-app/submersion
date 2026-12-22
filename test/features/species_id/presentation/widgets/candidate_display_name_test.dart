import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../species_id_fakes.dart';

/// A suggestion's name as every view shows it (issue #5448).
void main() {
  final german = lookupAppLocalizations(const Locale('de'));
  final english = lookupAppLocalizations(const Locale('en'));
  const names = PackNames({
    2: {'de': 'Brauner Chromis'},
  });

  test('a candidate outside the catalogue shows the name for the '
      'language', () {
    expect(candidateDisplayName(german, chromis, names), 'Brauner Chromis');
  });

  test('without a name for the language it keeps its English name', () {
    expect(
      candidateDisplayName(german, chromis, PackNames.empty),
      'Brown Chromis',
    );
    expect(candidateDisplayName(english, chromis, names), 'Brown Chromis');
  });

  test('a catalogue candidate shows the app\'s own translation', () {
    const named = PackNames({
      1: {'de': 'Anders'},
    });
    expect(
      candidateDisplayName(german, parrotfish, named),
      'Königin-Papageifisch',
    );
  });
}
