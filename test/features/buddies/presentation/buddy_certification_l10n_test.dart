import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/buddy_certification_l10n.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';
import 'package:submersion/features/certifications/presentation/certification_level_display.dart';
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

Buddy _buddy({String? level, String? agency, String? title}) {
  final now = DateTime(2026, 1, 1);
  return Buddy(
    id: 'b1',
    name: 'Alex',
    certificationLevel: level,
    certificationAgency: agency,
    certificationTitle: title,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final fr = lookupAppLocalizations(const Locale('fr'));
  final de = lookupAppLocalizations(const Locale('de'));

  group('buddyCertificationLineL10n', () {
    test('in English it matches the English certificationLine getter', () {
      final cases = [
        _buddy(),
        _buddy(agency: CertificationAgency.padi.name),
        _buddy(agency: CertificationAgency.other.name),
        _buddy(
          level: CertificationLevel.advancedOpenWater.name,
          agency: CertificationAgency.padi.name,
          title: 'Advanced Open Water',
        ),
        _buddy(
          level: CertificationLevel.diveMaster.name,
          agency: CertificationAgency.padi.name,
          title: 'Bill Ansell',
        ),
        _buddy(
          agency: CertificationAgency.padi.name,
          title: 'PADI Rescue Diver',
        ),
        _buddy(level: CertificationLevel.openWater.name, title: 'Open Water'),
      ];
      for (final b in cases) {
        expect(buddyCertificationLineL10n(b, en), b.certificationLine);
      }
    });

    test('a derived (level) line is rendered through the active locale', () {
      final b = _buddy(
        level: CertificationLevel.advancedNitrox.name,
        agency: CertificationAgency.tdi.name,
      );
      // The level name comes from the locale; the agency acronym does not.
      expect(
        buddyCertificationLineL10n(b, fr),
        '${CertificationLevel.advancedNitrox.localizedName(fr)} · TDI',
      );
      expect(
        buddyCertificationLineL10n(b, en),
        '${CertificationLevel.advancedNitrox.localizedName(en)} · TDI',
      );
      // English still equals the plain getter.
      expect(buddyCertificationLineL10n(b, en), b.certificationLine);
    });

    test('a custom "Name on the card" is never translated', () {
      final b = _buddy(
        agency: CertificationAgency.padi.name,
        title: 'Bill Ansell',
      );
      expect(buddyCertificationLineL10n(b, fr), 'Bill Ansell · PADI');
      expect(buddyCertificationLineL10n(b, en), 'Bill Ansell · PADI');
    });

    test('an agency spelled inside the custom title is not repeated', () {
      final b = _buddy(
        agency: CertificationAgency.padi.name,
        title: 'PADI - Rescue Diver',
      );
      expect(buddyCertificationLineL10n(b, fr), 'PADI - Rescue Diver');
    });

    // Hydration (`_withPrimaryCerts`) always fills certificationTitle, with
    // the English derived title when the card carries no name of its own, so
    // a buddy as the list really sees it has a title even then (issue #5743).
    group('a hydrated derived title', () {
      test('is translated like the level it repeats', () {
        final b = _buddy(
          level: CertificationLevel.cmas3StarDiver.name,
          agency: CertificationAgency.vdst.name,
          title: '3★ Diver',
        );
        expect(buddyCertificationLineL10n(b, de), '3★ Taucher · VDST');
        expect(
          buddyCertificationLineL10n(b, fr),
          '${CertificationLevel.cmas3StarDiver.localizedName(fr)} · VDST',
        );
        expect(buddyCertificationLineL10n(b, en), b.certificationLine);
      });

      test('an instructor card is translated', () {
        final b = _buddy(
          level: CertificationLevel.instructor.name,
          agency: CertificationAgency.ssi.name,
          title: 'Instructor',
        );
        expect(buddyCertificationLineL10n(b, de), 'Tauchlehrer · SSI');
      });

      test('a title derived from a level alone is translated', () {
        final b = _buddy(
          level: CertificationLevel.openWater.name,
          title: 'Open Water',
        );
        expect(
          buddyCertificationLineL10n(b, fr),
          CertificationLevel.openWater.localizedName(fr),
        );
      });

      test('a title derived from the agency alone stays the agency', () {
        final b = _buddy(agency: CertificationAgency.padi.name, title: 'PADI');
        expect(buddyCertificationLineL10n(b, de), 'PADI');
        expect(buddyCertificationLineL10n(b, en), b.certificationLine);
      });

      test('a level name merely containing the agency letters keeps it', () {
        final it = lookupAppLocalizations(const Locale('it'));
        final nl = lookupAppLocalizations(const Locale('nl'));
        Buddy b(CertificationLevel level, CertificationAgency agency) => _buddy(
          level: level.name,
          agency: agency.name,
          title: level.displayName,
        );
        // "ossigeno" contains "ssi"; "Reddingsduiker" contains "ddi".
        expect(
          buddyCertificationLineL10n(
            b(CertificationLevel.oxygenProvider, CertificationAgency.ssi),
            it,
          ),
          '${CertificationLevel.oxygenProvider.localizedName(it)} · SSI',
        );
        expect(
          buddyCertificationLineL10n(
            b(CertificationLevel.rescue, CertificationAgency.ddi),
            nl,
          ),
          '${CertificationLevel.rescue.localizedName(nl)} · DDI',
        );
        expect(
          buddyCertificationLineL10n(
            b(CertificationLevel.decompression, CertificationAgency.ssi),
            de,
          ),
          'Dekompression · SSI',
        );
        final en1 = b(
          CertificationLevel.assistantInstructor,
          CertificationAgency.ssi,
        );
        expect(buddyCertificationLineL10n(en1, en), en1.certificationLine);
        expect(en1.certificationLine, 'Assistant Instructor · SSI');
      });

      test('a custom level keeps its own name', () {
        final b = _buddy(
          level: 'ice-diver',
          agency: CertificationAgency.padi.name,
          title: 'Ice Diver',
        );
        expect(
          buddyCertificationLineL10n(b, de, catalog: _iceCatalog),
          'Ice Diver · PADI',
        );
      });
    });

    test('no certification -> null in every locale', () {
      expect(buddyCertificationLineL10n(_buddy(), en), isNull);
      expect(buddyCertificationLineL10n(_buddy(), fr), isNull);
      expect(
        buddyCertificationLineL10n(
          _buddy(agency: CertificationAgency.other.name),
          fr,
        ),
        isNull,
      );
    });
  });
}
