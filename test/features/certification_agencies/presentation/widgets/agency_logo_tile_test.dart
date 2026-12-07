import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/full_themes/submersion_theme.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/failing_asset_bundle.dart';

final _now = DateTime(2026, 12, 4);

final _catalog = CertificationCatalog(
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

Future<void> _pump(
  WidgetTester tester,
  String agencyId, {
  ThemeData? theme,
  AssetBundle? bundle,
}) async {
  final tile = AgencyLogoTile(
    agency: _catalog.agency(agencyId),
    width: 48,
    height: 48,
    radius: 8,
    badgeFontSize: 12,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? submersionLight,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: bundle == null
              ? tile
              : DefaultAssetBundle(bundle: bundle, child: tile),
        ),
      ),
    ),
  );
}

BoxDecoration _tileDecoration(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(AgencyLogoTile),
      matching: find.byType(DecoratedBox),
    ),
  );
  return box.decoration as BoxDecoration;
}

void main() {
  testWidgets('built-in agency shows its logo, fitted inside', (tester) async {
    await _pump(tester, CertificationAgency.padi.name);

    final image = tester.widget<Image>(find.byType(Image));
    expect(
      image.image,
      const AssetImage('assets/certification_agencies/padi.png'),
    );
    expect(image.fit, BoxFit.contain);
    expect(find.text('PADI'), findsNothing);
  });

  testWidgets('custom agency shows the badge', (tester) async {
    await _pump(tester, 'blueReef');

    expect(find.byType(Image), findsNothing);
    expect(find.text('Blue'), findsOneWidget);
  });

  testWidgets('other shows the badge', (tester) async {
    await _pump(tester, CertificationAgency.other.name);

    expect(find.byType(Image), findsNothing);
    expect(find.text('Othe'), findsOneWidget);
  });

  testWidgets('an unknown agency id shows the badge', (tester) async {
    await _pump(tester, 'deletedAgency');

    expect(find.byType(Image), findsNothing);
  });

  testWidgets('a logo that cannot be read falls back to the bare badge', (
    tester,
  ) async {
    await _pump(
      tester,
      CertificationAgency.padi.name,
      bundle: FailingAssetBundle(),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(find.text('PADI'), findsOneWidget);
    expect(_tileDecoration(tester).color, isNot(AppColors.logoPlate));
  });

  testWidgets('the tile appears only once the logo has decoded, and stays '
      'white in dark mode', (tester) async {
    // Start cold: an earlier test may have left the logo in the cache.
    imageCache
      ..clear()
      ..clearLiveImages();
    addTearDown(
      () => imageCache
        ..clear()
        ..clearLiveImages(),
    );
    await _pump(tester, CertificationAgency.dan.name, theme: submersionDark);

    // No empty white square before the first frame, and the box keeps its
    // size.
    expect(
      find.descendant(
        of: find.byType(AgencyLogoTile),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
    expect(tester.getSize(find.byType(AgencyLogoTile)), const Size(48, 48));

    await tester.runAsync(() async {
      final element = find.byType(Image).evaluate().single;
      await precacheImage((element.widget as Image).image, element);
    });
    await tester.pump();

    expect(_tileDecoration(tester).color, AppColors.logoPlate);
  });

  test('abbreviate keeps at most four characters', () {
    expect(AgencyLogoTile.abbreviate('FFESSM'), 'FFES');
    expect(AgencyLogoTile.abbreviate('DAN'), 'DAN');
    expect(
      AgencyLogoTile.abbreviate('\u{1F420}\u{1F420}\u{1F420} Reef'),
      '\u{1F420}\u{1F420}\u{1F420}',
    );
  });

  // Acronyms with separators (issue #1648) must not end on one.
  test('abbreviate drops a trailing separator', () {
    expect(AgencyLogoTile.abbreviate('NSS-CDS'), 'NSS');
    expect(AgencyLogoTile.abbreviate('KDP/CMAS'), 'KDP');
    expect(AgencyLogoTile.abbreviate('YMCA SCUBA'), 'YMCA');
    expect(AgencyLogoTile.abbreviate('----'), '----');
  });
}
