import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/presentation/buddy_field_adapter_l10n.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _iceCatalog = CertificationCatalog(
  agencies: const [],
  levels: [
    CustomCertificationLevel(
      id: 'ice-diver',
      diverId: 'a',
      agencyId: 'padi',
      name: 'Ice Diver',
      isProgression: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ],
);

void main() {
  const units = UnitFormatter(AppSettings());
  final de = lookupAppLocalizations(const Locale('de'));
  final en = lookupAppLocalizations(const Locale('en'));

  // The compact card's default subtitle and the table's columns format the
  // level and agency through the adapter (issue #5743).
  group('localizedBuddyFieldAdapter', () {
    test('names a certification level in the active locale', () {
      final adapter = localizedBuddyFieldAdapter(
        CertificationCatalog.builtInOnly,
        de,
      );
      expect(
        adapter.formatValue(
          BuddyField.certificationLevel,
          CertificationLevel.instructor.name,
          units,
        ),
        'Tauchlehrer',
      );
      expect(
        adapter.formatValue(
          BuddyField.certificationLevel,
          CertificationLevel.cmas3StarDiver.name,
          units,
        ),
        '3★ Taucher',
      );
    });

    test('names a certification agency in the active locale', () {
      final adapter = localizedBuddyFieldAdapter(
        CertificationCatalog.builtInOnly,
        de,
      );
      expect(
        adapter.formatValue(
          BuddyField.certificationAgency,
          CertificationAgency.other.name,
          units,
        ),
        'Sonstige',
      );
      expect(
        adapter.formatValue(
          BuddyField.certificationAgency,
          CertificationAgency.ssi.name,
          units,
        ),
        'SSI',
      );
    });

    test('a custom level keeps its own name', () {
      final adapter = localizedBuddyFieldAdapter(_iceCatalog, de);
      expect(
        adapter.formatValue(BuddyField.certificationLevel, 'ice-diver', units),
        'Ice Diver',
      );
    });

    test('in English it matches the English adapter', () {
      final english = BuddyFieldAdapter.withCatalog(
        CertificationCatalog.builtInOnly,
      );
      final localized = localizedBuddyFieldAdapter(
        CertificationCatalog.builtInOnly,
        en,
      );
      for (final level in CertificationLevel.values) {
        expect(
          localized.formatValue(
            BuddyField.certificationLevel,
            level.name,
            units,
          ),
          english.formatValue(BuddyField.certificationLevel, level.name, units),
          reason: level.name,
        );
      }
      for (final agency in CertificationAgency.values) {
        expect(
          localized.formatValue(
            BuddyField.certificationAgency,
            agency.name,
            units,
          ),
          english.formatValue(
            BuddyField.certificationAgency,
            agency.name,
            units,
          ),
          reason: agency.name,
        );
      }
    });

    test('other fields and placeholders are unchanged', () {
      final adapter = localizedBuddyFieldAdapter(
        CertificationCatalog.builtInOnly,
        de,
      );
      expect(
        adapter.formatValue(BuddyField.certificationLevel, null, units),
        '--',
      );
      expect(adapter.formatValue(BuddyField.diveCount, 12, units), '12');
    });
  });
}
