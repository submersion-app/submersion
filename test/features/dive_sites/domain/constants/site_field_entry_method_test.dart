import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_sites/domain/constants/site_field.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  final adapter = SiteFieldAdapter.instance;

  SiteWithCount wrap(DiveSite site) =>
      SiteWithDiveCount(site: site, diveCount: 0);

  test('entryType extracts the real entry method column', () {
    // The enum member keeps its historical name so saved table layouts that
    // reference "entryType" keep loading; only what it reads changed.
    const site = DiveSite(id: 's', name: 'S', entryMethods: [EntryMethod.boat]);
    expect(
      adapter.extractValue(SiteField.entryType, wrap(site)),
      EntryMethod.boat.displayName,
    );
  });

  test('exitMethod extracts the real exit method column', () {
    const site = DiveSite(
      id: 's',
      name: 'S',
      exitMethods: [EntryMethod.ladder],
    );
    expect(
      adapter.extractValue(SiteField.exitMethod, wrap(site)),
      EntryMethod.ladder.displayName,
    );
  });

  test('both are null when unset', () {
    const site = DiveSite(id: 's', name: 'S');
    expect(adapter.extractValue(SiteField.entryType, wrap(site)), isNull);
    expect(adapter.extractValue(SiteField.exitMethod, wrap(site)), isNull);
  });

  test('waterType still extracts the real column', () {
    const site = DiveSite(id: 's', name: 'S', waterType: WaterType.salt);
    expect(
      adapter.extractValue(SiteField.waterType, wrap(site)),
      WaterType.salt.displayName,
    );
  });

  test('several methods are listed in order (#2054)', () {
    const site = DiveSite(
      id: 's',
      name: 'S',
      entryMethods: [EntryMethod.backRoll, EntryMethod.giantStride],
      exitMethods: [EntryMethod.ladder, EntryMethod.platform],
    );
    expect(
      adapter.extractValue(SiteField.entryType, wrap(site)),
      'Back Roll, Giant Stride',
    );
    expect(
      adapter.extractValue(SiteField.exitMethod, wrap(site)),
      'Ladder, Platform',
    );
  });

  group('with l10n (on-screen table, cards and sheet, #6380)', () {
    const site = DiveSite(
      id: 's',
      name: 'S',
      entryMethods: [EntryMethod.shore, EntryMethod.boat],
      exitMethods: [EntryMethod.shore, EntryMethod.boat],
    );

    test('a shore or boat exit never reads as an entry', () {
      final en = SiteFieldAdapter(l10n: AppLocalizationsEn());
      for (final field in [SiteField.entryType, SiteField.exitMethod]) {
        expect(en.extractValue(field, wrap(site)), 'Shore, Boat');
      }
    });

    test('methods follow the app language', () {
      final de = SiteFieldAdapter(l10n: AppLocalizationsDe());
      for (final field in [SiteField.entryType, SiteField.exitMethod]) {
        expect(de.extractValue(field, wrap(site)), 'Ufer, Boot');
      }
    });

    // The table keeps its sorted rows while its adapter compares equal
    // (#3850), and the list builds one adapter per build.
    test('adapters for the same l10n are equal, others are not', () {
      final l10n = AppLocalizationsEn();
      final a = SiteFieldAdapter(l10n: l10n);
      expect(a, SiteFieldAdapter(l10n: l10n));
      expect(a.hashCode, SiteFieldAdapter(l10n: l10n).hashCode);
      expect(a, isNot(SiteFieldAdapter(l10n: AppLocalizationsDe())));
      expect(a, isNot(SiteFieldAdapter.instance));
    });
  });
}
