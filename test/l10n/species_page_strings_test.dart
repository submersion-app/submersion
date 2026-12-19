import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  test('Species page strings exist in English', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    expect(l10n.marineLife_speciesPage_title, 'Species');
    expect(l10n.marineLife_speciesPage_speciesCount(1), '1 species');
    expect(l10n.marineLife_speciesPage_sightingsCount(7), '7 sightings');
    expect(l10n.marineLife_speciesPage_divesCount(1), '1 dive');
    expect(
      l10n.marineLife_speciesPage_lastSeen('Jan 15, 2024'),
      'Last seen Jan 15, 2024',
    );
    expect(l10n.marineLife_speciesDetail_showAll(12), 'Show all (12)');
    expect(l10n.marineLife_speciesDetail_countTimes(3), '× 3');
    expect(l10n.insights_marineLife_seeAllSpecies_title, 'See all species');
  });

  test('the list controls say what they are', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    expect(
      l10n.marineLife_speciesPage_sortLabel('Most dives'),
      'Sort: Most dives',
    );
    expect(
      l10n.marineLife_speciesPage_groupLabel(
        l10n.marineLife_speciesPage_groupBy_noneShort,
      ),
      'Group: None',
    );
    // Rendered, not argument by argument: the generated method takes its
    // placeholders in the order the ARB declares them.
    expect(
      l10n.marineLife_speciesPage_lifeListLine(12, '300 species', '2026'),
      '300 species · 12 new in 2026',
    );
    expect(l10n.marineLife_speciesDetail_descriptionMore, 'Show more');
    expect(l10n.marineLife_speciesDetail_descriptionLess, 'Show less');
  });

  test('one new species reads in the singular', () async {
    // The adjective after the count agrees with it.
    for (final (locale, one, many) in [
      ('es', 'nueva en', 'nuevas en'),
      ('fr', 'nouvelle en', 'nouvelles en'),
      ('it', 'nuova nel', 'nuove nel'),
      ('pt', 'nova em', 'novas em'),
      ('he', 'חדש ב-', 'חדשים ב-'),
    ]) {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      expect(
        l10n.marineLife_speciesPage_lifeListLine(1, 'S', '2027'),
        contains('1 $one'),
        reason: locale,
      );
      expect(
        l10n.marineLife_speciesPage_lifeListLine(3, 'S', '2027'),
        contains('3 $many'),
        reason: locale,
      );
    }
  });

  test('the list controls are translated in every locale', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.languageCode == 'en') continue;
      final l10n = await AppLocalizations.delegate.load(locale);
      final reason = locale.languageCode;
      expect(
        l10n.marineLife_speciesPage_sortLabel('X'),
        allOf(contains('X'), isNot(en.marineLife_speciesPage_sortLabel('X'))),
        reason: reason,
      );
      expect(
        l10n.marineLife_speciesPage_groupLabel('X'),
        allOf(contains('X'), isNot(en.marineLife_speciesPage_groupLabel('X'))),
        reason: reason,
      );
      expect(
        l10n.marineLife_speciesPage_groupBy_noneShort,
        isNot(en.marineLife_speciesPage_groupBy_noneShort),
        reason: reason,
      );
      final line = l10n.marineLife_speciesPage_lifeListLine(12, 'S', '2026');
      expect(
        line,
        allOf(contains('S'), contains('12'), contains('2026')),
        reason: reason,
      );
      expect(
        line,
        isNot(en.marineLife_speciesPage_lifeListLine(12, 'S', '2026')),
        reason: reason,
      );
    }
  });

  test('Species page strings are translated, not English, in German', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('de'));

    expect(l10n.marineLife_speciesPage_title, 'Arten');
    expect(l10n.marineLife_speciesPage_divesCount(2), '2 Tauchgänge');
    expect(
      l10n.insights_marineLife_seeAllSpecies_title,
      isNot('See all species'),
    );
  });
}
