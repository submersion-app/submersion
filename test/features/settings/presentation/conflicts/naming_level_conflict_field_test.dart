import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/conflicts/catalogue/conflict_field_catalogue.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_field.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A sync conflict over the marine life naming level (issue #5844) reads in
/// the setting's own words.
void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  test('labels the column and each stored level', () {
    final field = conflictFieldFor('diverSettings', 'marineLifeNamingLevel');
    expect(field.label(l10n), l10n.settings_speciesId_levelTitle);
    expect(field.kind, FieldKind.enumValue);
    expect(field.enumLabel!(l10n, 'surer'), l10n.settings_speciesId_levelSurer);
    expect(
      field.enumLabel!(l10n, 'balanced'),
      l10n.settings_speciesId_levelBalanced,
    );
    expect(field.enumLabel!(l10n, 'eager'), l10n.settings_speciesId_levelEager);
    expect(field.enumLabel!(l10n, 'fromANewerPeer'), isNull);
  });

  test('labels the clock the level syncs under', () {
    final field = conflictFieldFor('diverSettings', 'marineLifeNamingLevelHlc');
    expect(
      field.label(l10n),
      l10n.settings_conflict_field_marineLifeNamingLevelHlc,
    );
    expect(field.kind, FieldKind.opaque);
  });
}
