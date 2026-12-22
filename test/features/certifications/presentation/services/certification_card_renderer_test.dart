import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/services/certification_card_renderer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/failing_asset_bundle.dart';

final _now = DateTime(2026, 8, 9);

Certification _cert({DateTime? issueDate, String? agency}) => Certification(
  id: 'cert-1',
  name: 'Open Water Diver',
  agency: agency ?? CertificationAgency.padi.name,
  cardNumber: '1802G4921',
  issueDate: issueDate,
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  // Canvas rasterization needs the engine bindings; these are plain tests, so
  // nothing else initializes them.
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  Future<Uint8List> card() async {
    final bytes = await CertificationCardRenderer.generateCardImage(
      certification: _cert(issueDate: DateTime(2018, 3, 14)),
      diverName: 'Eric Griffin',
      l10n: l10n,
    );
    expect(bytes, isNotNull);
    return bytes!;
  }

  Future<Uint8List> certificate(DateFormatPreference dateFormat) async {
    final bytes = await CertificationCardRenderer.generateCertificateImage(
      certification: _cert(issueDate: DateTime(2018, 3, 14)),
      diverName: 'Eric Griffin',
      l10n: l10n,
      dateFormat: dateFormat,
    );
    expect(bytes, isNotNull);
    return bytes!;
  }

  group('CertificationCardRenderer.formatDate', () {
    test('orders month first for a month-first diver', () {
      expect(
        CertificationCardRenderer.formatDate(
          DateTime(2018, 3, 14),
          DateFormatPreference.mmddyyyy,
        ),
        '03/14/2018',
      );
    });

    test('orders day first for a day-first diver', () {
      expect(
        CertificationCardRenderer.formatDate(
          DateTime(2018, 3, 14),
          DateFormatPreference.ddmmyyyy,
        ),
        '14/03/2018',
      );
    });

    test('orders day first for the spelled day-first preference', () {
      expect(
        CertificationCardRenderer.formatDate(
          DateTime(2018, 3, 14),
          DateFormatPreference.dMMMYYYY,
        ),
        '14 Mar 2018',
      );
    });
  });

  group('CertificationCardRenderer card image', () {
    // The card image deliberately stays month/year, mirroring the physical
    // card it imitates -- there is no day to reorder, so it takes no date
    // preference. Only the certificate image below prints a full date.
    test('is deterministic', () async {
      expect(await card(), equals(await card()));
    });

    test('renders without an issue date', () async {
      final bytes = await CertificationCardRenderer.generateCardImage(
        certification: _cert(),
        diverName: 'Eric Griffin',
        l10n: l10n,
      );

      expect(bytes, isNotNull);
    });
  });

  group('CertificationCardRenderer card image agency logo (issue #5349)', () {
    /// The RGBA pixel at ([x], [y]) of a rendered PNG.
    Future<List<int>> pixelAt(Uint8List png, int x, int y) async {
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final i = (y * image.width + x) * 4;
      return [for (var k = 0; k < 4; k++) data.getUint8(i + k)];
    }

    Future<Uint8List> render(String agency) async {
      final bytes = await CertificationCardRenderer.generateCardImage(
        certification: _cert(agency: agency),
        diverName: 'Eric Griffin',
        l10n: l10n,
      );
      expect(bytes, isNotNull);
      return bytes!;
    }

    // (40, 72) is inside the plate's bottom padding and below the white name
    // text a card without a logo draws at the same corner.
    test('a built-in agency card draws a white plate top left', () async {
      final png = await render(CertificationAgency.padi.name);

      expect(await pixelAt(png, 40, 72), [255, 255, 255, 255]);
    });

    test('a custom agency card draws no plate', () async {
      final catalog = CertificationCatalog(
        agencies: [
          CustomCertificationAgency(
            id: 'blueReef',
            diverId: 'diver-1',
            name: 'Blue Reef Academy',
            colorArgb: 0xFF00838F,
            isShared: true,
            createdAt: _now,
            updatedAt: _now,
          ),
        ],
      );
      final png = (await CertificationCardRenderer.generateCardImage(
        certification: _cert(agency: 'blueReef'),
        diverName: 'Eric Griffin',
        l10n: l10n,
        catalog: catalog,
      ))!;

      expect(await pixelAt(png, 40, 72), isNot([255, 255, 255, 255]));
    });

    test('a logo that cannot be read falls back to the name', () async {
      final png = (await CertificationCardRenderer.generateCardImage(
        certification: _cert(),
        diverName: 'Eric Griffin',
        l10n: l10n,
        assetBundle: FailingAssetBundle(),
      ))!;

      expect(await pixelAt(png, 40, 72), isNot([255, 255, 255, 255]));
    });

    test('an agency with no logo draws no plate', () async {
      final png = await render(CertificationAgency.other.name);

      expect(await pixelAt(png, 40, 72), isNot([255, 255, 255, 255]));
    });
  });

  group('CertificationCardRenderer certificate image', () {
    test('is deterministic for a given date preference', () async {
      expect(
        await certificate(DateFormatPreference.mmmDYYYY),
        equals(await certificate(DateFormatPreference.mmmDYYYY)),
      );
    });

    test('changes with the diver date preference', () async {
      expect(
        await certificate(DateFormatPreference.dMMMYYYY),
        isNot(equals(await certificate(DateFormatPreference.mmmDYYYY))),
      );
    });
  });
}
