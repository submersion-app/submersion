import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/domain/flag_catalogue.dart';
import 'package:submersion/features/training/presentation/flag_strings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Every string the topic shows in [l10n]'s language.
List<String> _allStrings(AppLocalizations l10n) => [
  l10n.training_reference_flags_title,
  l10n.training_reference_flags_subtitle,
  l10n.training_flags_briefingNote,
  l10n.training_flags_sources,
  for (final g in FlagGroup.values) flagGroupTitle(l10n, g),
  for (final e in kFlagCatalogue) ...[
    flagText(l10n, e).name,
    flagText(l10n, e).means,
    ?flagText(l10n, e).where,
  ],
];

FlagEntry _entry(String id) => kFlagCatalogue.singleWhere((e) => e.id == id);

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    test('every flag and group has its words in $locale', () async {
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final s in _allStrings(l10n)) {
        expect(s.trim(), isNotEmpty, reason: '$locale');
      }
      expect(l10n.training_flags_sources, contains('CC BY-SA 4.0'));
    });
  }

  test('where is set exactly for regional entries', () async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final e in kFlagCatalogue) {
        expect(
          flagText(l10n, e).where != null,
          e.regional,
          reason: '$locale ${e.id}',
        );
      }
    }
  });

  test('other languages are translated, not English fallbacks', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.languageCode == 'en') continue;
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final e in kFlagCatalogue) {
        final t = flagText(l10n, e);
        final english = flagText(en, e);
        expect(t.means, isNot(english.means), reason: '$locale ${e.id}');
        if (e.regional) {
          expect(t.where, isNot(english.where), reason: '$locale ${e.id}');
        }
      }
      expect(
        l10n.training_flags_briefingNote,
        isNot(en.training_flags_briefingNote),
        reason: '$locale',
      );
      expect(
        l10n.training_reference_flags_subtitle,
        isNot(en.training_reference_flags_subtitle),
        reason: '$locale',
      );
    }
  });

  test('code flag names keep their Latin letter', () async {
    const letters = {
      'alpha': ['A'],
      'oscar': ['O'],
      'victor': ['V'],
      'whiskey': ['W'],
      'november_charlie': ['N', 'C'],
    };
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      letters.forEach((id, expected) {
        final name = flagText(l10n, _entry(id)).name;
        for (final letter in expected) {
          expect(name, contains(letter), reason: '$locale $id');
        }
      });
    }
  });

  test('no figure with a unit in any flag string', () async {
    final unit = RegExp(r'\d\s*(m|ft|min|bar|h)\b');
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final s in _allStrings(l10n)) {
        expect(unit.hasMatch(s), isFalse, reason: '$locale: $s');
      }
    }
  });

  test('an id the catalogue lacks is an error', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(
      () => flagText(en, const FlagEntry('nope', FlagGroup.codeFlags)),
      throwsArgumentError,
    );
  });

  test('sources line names every source', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    for (final source in [
      'International Code of Signals',
      'COLREGS',
      'RNLI',
      'United States Lifesaving Association',
    ]) {
      expect(en.training_flags_sources, contains(source));
    }
  });
}
