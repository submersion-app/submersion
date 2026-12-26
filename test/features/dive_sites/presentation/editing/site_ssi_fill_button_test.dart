import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_location_card_editor.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart';
import 'package:submersion/features/weather/data/services/elevation_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../support/fake_ssi_site_fetch.dart';
import 'site_editor_harness.dart';

const _link =
    'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845';
const _at = GeoPoint(-3.8481, -32.4408);
const _place = PlaceLookup(
  country: 'Brazil',
  countryCode: 'BR',
  region: 'Pernambuco',
  locality: 'Fernando de Noronha',
  bodyOfWater: 'Atlantic Ocean',
);

final _site = SsiDiveSite(
  id: '107845',
  name: 'Laje Dois Irmãos',
  location: _at,
  pageUrl: Uri.parse(_link),
);

/// An elevation lookup that finds [metres], nothing by default, and keeps
/// where it was asked.
class _Elevation extends ElevationService {
  _Elevation([this.metres]);

  final double? metres;
  final asked = <GeoPoint>[];

  @override
  Future<double?> fetchElevation({
    required double latitude,
    required double longitude,
  }) async {
    asked.add(GeoPoint(latitude, longitude));
    return metres;
  }
}

/// A device whose position never arrives.
class _NoFixYet implements LocationService {
  final fix = Completer<LocationResult?>();

  @override
  Future<LocationResult?> getCurrentLocation({
    bool includeGeocoding = true,
    Duration timeout = const Duration(seconds: 15),
    String languageCode = LocationService.defaultLanguageCode,
  }) => fix.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// "From SSI" on the site's Location card (issue #5659).
void main() {
  final l = AppLocalizationsEn();
  late FakeSsiSiteFetch ssi;
  late FakePlaceLookup places;
  late _Elevation elevation;

  setUp(() {
    ssi = FakeSsiSiteFetch();
    places = FakePlaceLookup(_place);
    elevation = _Elevation();
  });

  final fromSsi = find.byKey(const ValueKey('site-edit-from-ssi'));
  final field = find.byKey(const ValueKey('site-ssi-fill-field'));
  final submit = find.byKey(const ValueKey('site-ssi-fill-submit'));

  Future<SiteEditorHarness> pump(
    WidgetTester tester, {
    DiveSite site = const DiveSite(id: 's1', name: ''),
    DeviceCapabilities? device,
    LocationService? location,
    Size size = const Size(800, 1200),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpSiteEditor(
      tester,
      site,
      (session) => SiteLocationCardEditor(
        session: session,
        pickLocation: (_, _) async => null,
      ),
      overrides: [
        ssiSiteFetchServiceProvider.overrideWithValue(ssi),
        locationServiceProvider.overrideWithValue(location ?? places),
        elevationServiceProvider.overrideWithValue(elevation),
        if (device != null)
          deviceCapabilitiesProvider.overrideWithValue(device),
      ],
    );
  }

  /// Opens the sheet, asks for the link and leaves SSI's answer pending.
  Future<void> ask(WidgetTester tester) async {
    await tester.tap(fromSsi);
    await tester.pumpAndSettle();
    await tester.enterText(field, _link);
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
  }

  Future<void> found(WidgetTester tester, [SsiDiveSite? site]) async {
    ssi.asked.single.answer.complete(SsiSiteFound(site ?? _site));
    await tester.pumpAndSettle();
  }

  ButtonStyleButton button(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(fromSsi);

  testWidgets('sits after Pick from Map, as one more way to place the site', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(l.diveSites_edit_gps_fromSsi), findsOneWidget);
    expect(button(tester), isA<TextButton>());
    final wrap = tester.widget<Wrap>(
      find.ancestor(of: fromSsi, matching: find.byType(Wrap)).first,
    );
    expect(wrap.children, hasLength(3));
    expect(
      tester.getTopLeft(fromSsi).dx,
      greaterThan(
        tester.getTopLeft(find.text(l.diveSites_edit_gps_pickFromMap)).dx,
      ),
    );
  });

  testWidgets('is left out in a browser, which may not read the page', (
    tester,
  ) async {
    await pump(tester, device: DeviceCapabilities.web);

    expect(fromSsi, findsNothing);
    expect(find.text(l.diveSites_edit_gps_pickFromMap), findsOneWidget);
  });

  testWidgets('fills the site, says how much, and looks up its altitude', (
    tester,
  ) async {
    final harness = await pump(tester);
    await ask(tester);
    await found(tester);
    final session = harness.session;

    expect(session.valueOf(siteNameField), 'Laje Dois Irmãos');
    expect(session.valueOf(siteLocationField), _at);
    expect(session.valueOf(siteWebsiteField), _link);
    expect(session.valueOf(siteCountryField), 'Brazil');
    expect(session.valueOf(siteCountryCodeField), 'BR');
    expect(session.valueOf(siteRegionField), 'Pernambuco');
    expect(session.valueOf(siteBodyOfWaterField), 'Atlantic Ocean');
    expect(find.text(l.diveSites_ssiFill_filled(7)), findsOneWidget);
    expect(find.text(l.diveSites_list_merge_undo), findsOneWidget);
    expect(places.asked, hasLength(1));

    await tester.pump(const Duration(seconds: 2));
    expect(elevation.asked, [_at]);
  });

  testWidgets('Undo takes the fill back', (tester) async {
    final harness = await pump(tester);
    await ask(tester);
    await found(tester);

    await tester.tap(find.text(l.diveSites_list_merge_undo));
    await tester.pumpAndSettle();
    final session = harness.session;

    expect(session.valueOf(siteNameField), '');
    expect(session.valueOf(siteLocationField), isNull);
    expect(session.valueOf(siteWebsiteField), isNull);
    expect(session.valueOf(siteCountryField), isNull);
    expect(session.changedCardIds, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(elevation.asked, isEmpty);
  });

  testWidgets('Undo takes back the altitude the position brought', (
    tester,
  ) async {
    elevation = _Elevation(1800);
    final harness = await pump(tester);
    await ask(tester);
    await found(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(harness.session.valueOf(siteAltitudeField), 1800);

    await tester.tap(find.text(l.diveSites_list_merge_undo));
    await tester.pumpAndSettle();

    expect(harness.session.valueOf(siteLocationField), isNull);
    expect(harness.session.valueOf(siteAltitudeField), isNull);
  });

  testWidgets('Undo after the diver moved the site looks its altitude up '
      'again', (tester) async {
    const elsewhere = GeoPoint(10.1166, 99.8119);
    elevation = _Elevation(1800);
    final harness = await pump(tester);
    await ask(tester);
    await found(tester);
    await tester.pump(const Duration(seconds: 2));
    final session = harness.session;
    expect(session.valueOf(siteAltitudeField), 1800);
    // The diver's own position, by any way of giving one.
    session.set(siteLocationField, elsewhere);
    await tester.pump();

    await tester.tap(find.text(l.diveSites_list_merge_undo));
    await tester.pump();

    // Theirs stays, without the altitude of the place SSI gave.
    expect(session.valueOf(siteLocationField), elsewhere);
    expect(session.valueOf(siteAltitudeField), isNull);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(elevation.asked, [_at, elsewhere]);
    expect(session.valueOf(siteAltitudeField), 1800);
  });

  testWidgets('Undo looks up no altitude for a site that had none', (
    tester,
  ) async {
    final harness = await pump(
      tester,
      site: const DiveSite(id: 's1', name: '', location: GeoPoint(10, 20)),
    );
    await ask(tester);
    await found(tester);

    await tester.tap(find.text(l.diveSites_list_merge_undo));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(elevation.asked, isEmpty);
    expect(harness.session.valueOf(siteAltitudeField), isNull);
  });

  testWidgets('says so when the site has every detail already', (tester) async {
    await pump(
      tester,
      site: const DiveSite(
        id: 's1',
        name: 'My reef',
        location: GeoPoint(10, 20),
        website: 'https://example.org',
      ),
    );
    await ask(tester);
    await found(tester);

    expect(find.text(l.diveSites_ssiFill_nothingToFill), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
  });

  testWidgets('asks for no place of a site that keeps its position', (
    tester,
  ) async {
    final harness = await pump(
      tester,
      site: const DiveSite(id: 's1', name: '', location: GeoPoint(10, 20)),
    );
    await ask(tester);
    await found(tester);

    expect(places.asked, isEmpty);
    expect(harness.session.valueOf(siteLocationField), const GeoPoint(10, 20));
    expect(find.text(l.diveSites_ssiFill_filled(2)), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(elevation.asked, isEmpty);
  });

  testWidgets('opens the Contact card it gave a website', (tester) async {
    final harness = await pump(tester);
    expect(harness.controller.openCardIds, isEmpty);

    await ask(tester);
    await found(tester);

    expect(harness.controller.openCardIds, {siteWebsiteField.cardId});
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('leaves the cards alone when the website was kept', (
    tester,
  ) async {
    final harness = await pump(
      tester,
      site: const DiveSite(id: 's1', name: '', website: 'https://example.org'),
    );
    await ask(tester);
    await found(tester);

    expect(harness.controller.openCardIds, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('writes nothing once the sitting has ended', (tester) async {
    final harness = await pump(tester);
    final session = harness.session;
    await ask(tester);

    harness.controller.lock();
    await tester.pump();
    await found(tester);

    expect(session.isDisposed, isTrue);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('looks up the altitude even when the card closed meanwhile', (
    tester,
  ) async {
    elevation = _Elevation(1800);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = await pumpSiteEditor(
      tester,
      const DiveSite(id: 's1', name: ''),
      (session) => ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, isShown, _) => isShown
            ? SiteLocationCardEditor(
                session: session,
                pickLocation: (_, _) async => null,
              )
            : const SizedBox.shrink(),
      ),
      overrides: [
        ssiSiteFetchServiceProvider.overrideWithValue(ssi),
        locationServiceProvider.overrideWithValue(places),
        elevationServiceProvider.overrideWithValue(elevation),
      ],
    );
    await ask(tester);

    // Under the sheet, the page lays itself out again without the card.
    shown.value = false;
    await tester.pump();
    expect(find.byType(SiteLocationCardEditor), findsNothing);
    await found(tester);
    await tester.pump(const Duration(seconds: 2));

    expect(harness.session.valueOf(siteLocationField), _at);
    expect(elevation.asked, [_at]);
    expect(harness.session.valueOf(siteAltitudeField), 1800);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waits while the device is finding its position', (tester) async {
    final device = _NoFixYet();
    await pump(tester, location: device);
    expect(button(tester).onPressed, isNotNull);

    await tester.tap(find.text(l.diveSites_edit_gps_useMyLocation));
    await tester.pump();
    expect(button(tester).onPressed, isNull);

    device.fix.complete(null);
    await tester.pumpAndSettle();
    expect(button(tester).onPressed, isNotNull);
  });

  testWidgets('the three buttons wrap on a narrow phone', (tester) async {
    await pump(tester, size: const Size(320, 900));

    expect(fromSsi, findsOneWidget);
    expect(
      tester.getTopLeft(fromSsi).dy,
      greaterThan(
        tester.getTopLeft(find.text(l.diveSites_edit_gps_useMyLocation)).dy,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
