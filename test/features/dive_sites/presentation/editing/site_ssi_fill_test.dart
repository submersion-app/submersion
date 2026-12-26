import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/site_contact_rules.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_coordinate_rows.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_location_rules.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_ssi_fill.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import 'site_editor_harness.dart';

const _page =
    'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845';
const _at = GeoPoint(-3.8481, -32.4408);

final _ssi = SsiDiveSite(
  id: '107845',
  name: 'Laje Dois Irmãos',
  location: _at,
  pageUrl: Uri.parse(_page),
);

const _place = PlaceLookup(
  country: 'Brazil',
  countryCode: 'BR',
  region: 'Pernambuco',
  locality: 'Fernando de Noronha',
  bodyOfWater: 'Atlantic Ocean',
);

/// Filling a site's empty details from an SSI dive site (issue #5659).
void main() {
  EditSession<DiveSite> sittingOn(DiveSite site) {
    final controller = RecordEditController<DiveSite>(onSave: (_) async {})
      ..unlock(site);
    addTearDown(controller.dispose);
    return controller.session!;
  }

  const empty = DiveSite(id: 's1', name: '');

  /// The eight values a fill may write, as the sitting holds them.
  List<Object?> detailsOf(EditSession<DiveSite> session) => [
    session.valueOf(siteNameField),
    session.valueOf(siteLocationField),
    session.valueOf(siteWebsiteField),
    session.valueOf(siteCountryField),
    session.valueOf(siteCountryCodeField),
    session.valueOf(siteRegionField),
    session.valueOf(siteCityField),
    session.valueOf(siteBodyOfWaterField),
  ];

  const filled = [
    'Laje Dois Irmãos',
    _at,
    _page,
    'Brazil',
    'BR',
    'Pernambuco',
    'Fernando de Noronha',
    'Atlantic Ocean',
  ];

  test('fills every empty detail of a new site', () {
    final session = sittingOn(empty);

    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(detailsOf(session), filled);
    // The name, the position, the website and four place names: a country
    // and its code are one detail.
    expect(fill.count, 7);
    expect(fill.filledPosition, isTrue);
    expect(fill.filledWebsite, isTrue);
    // A website the Contact card would refuse would block Save.
    expect(isValidSiteWebsite(session.valueOf(siteWebsiteField)), isTrue);
  });

  test('keeps a name the site has', () {
    final session = sittingOn(const DiveSite(id: 's1', name: 'My reef'));

    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(session.valueOf(siteNameField), 'My reef');
    expect(fill.count, 6);
  });

  test('keeps a position the site has, and its place names', () {
    const here = GeoPoint(10, 20);
    final session = sittingOn(
      const DiveSite(id: 's1', name: '', location: here),
    );

    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(session.valueOf(siteLocationField), here);
    expect(session.valueOf(siteCountryField), isNull);
    expect(session.valueOf(siteRegionField), isNull);
    expect(fill.count, 2);
    expect(fill.filledPosition, isFalse);
  });

  test('keeps a website the site has', () {
    final session = sittingOn(
      const DiveSite(id: 's1', name: '', website: 'https://example.org'),
    );

    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(session.valueOf(siteWebsiteField), 'https://example.org');
    expect(fill.filledWebsite, isFalse);
  });

  test('leaves half-typed coordinates and their place alone', () {
    final session = sittingOn(empty);
    rememberSiteHalfTypedCoordinates(session, true);

    expect(siteTakesSsiPosition(session), isFalse);
    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(session.valueOf(siteLocationField), isNull);
    expect(session.valueOf(siteCountryField), isNull);
    expect(fill.count, 2);
    expect(fill.filledPosition, isFalse);
  });

  test('fills no place names for a site SSI gives no position', () {
    final session = sittingOn(empty);
    final unplaced = SsiDiveSite(
      id: '107845',
      name: 'Laje Dois Irmãos',
      pageUrl: Uri.parse(_page),
    );

    final fill = fillSiteFromSsi(session, unplaced, place: _place);

    expect(session.valueOf(siteLocationField), isNull);
    expect(session.valueOf(siteCountryField), isNull);
    expect(fill.count, 2);
  });

  test('leaves the name blank for a site SSI gives no name', () {
    final session = sittingOn(empty);
    final unnamed = SsiDiveSite(
      id: '107845',
      location: _at,
      pageUrl: Uri.parse(_page),
    );

    fillSiteFromSsi(session, unnamed, place: _place);

    expect(session.valueOf(siteNameField), '');
    expect(session.valueOf(siteLocationField), _at);
  });

  test('keeps a country the site has and fills the other place names', () {
    final session = sittingOn(
      const DiveSite(id: 's1', name: '', country: 'Brasil'),
    );

    final fill = fillSiteFromSsi(session, _ssi, place: _place);

    expect(session.valueOf(siteCountryField), 'Brasil');
    expect(session.valueOf(siteRegionField), 'Pernambuco');
    expect(session.valueOf(siteBodyOfWaterField), 'Atlantic Ocean');
    // The name, the position, the website and three place names.
    expect(fill.count, 6);
  });

  test('fills the position alone when its place could not be looked up', () {
    final session = sittingOn(empty);

    final fill = fillSiteFromSsi(session, _ssi);

    expect(session.valueOf(siteLocationField), _at);
    expect(session.valueOf(siteCountryField), isNull);
    expect(fill.count, 3);
  });

  test('says so when there is nothing to fill', () {
    final session = sittingOn(
      const DiveSite(
        id: 's1',
        name: 'My reef',
        location: GeoPoint(10, 20),
        website: 'https://example.org',
      ),
    );
    final before = detailsOf(session);

    final fill = fillSiteFromSsi(session, _ssi, place: _place);
    fill.undo();

    expect(fill.count, 0);
    expect(detailsOf(session), before);
    expect(session.changedCardIds, isEmpty);
  });

  group('undo', () {
    test('puts back everything the fill wrote', () {
      final session = sittingOn(empty);
      final before = detailsOf(session);

      fillSiteFromSsi(session, _ssi, place: _place).undo();

      expect(detailsOf(session), before);
    });

    test('keeps what the diver has changed since', () {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      session.set(siteNameField, 'Two Brothers');
      session.set(siteRegionField, 'Noronha');

      fill.undo();

      expect(session.valueOf(siteNameField), 'Two Brothers');
      expect(session.valueOf(siteRegionField), 'Noronha');
      expect(session.valueOf(siteLocationField), isNull);
      expect(session.valueOf(siteWebsiteField), isNull);
      expect(session.valueOf(siteCountryField), isNull);
      expect(session.valueOf(siteCountryCodeField), isNull);
    });

    test('keeps the position while coordinates are being typed over it', () {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      rememberSiteHalfTypedCoordinates(session, true);

      fill.undo();

      expect(session.valueOf(siteLocationField), _at);
      expect(session.valueOf(siteNameField), '');
    });
  });

  group('undo and the altitude the filled position brought', () {
    /// The lookup that follows a move, answering [metres] at once.
    Future<void> altitudeArrives(
      EditSession<DiveSite> session,
      double metres,
    ) async {
      scheduleAltitudeAfterMove(
        session,
        (_) async => metres,
        delay: Duration.zero,
      );
      await session.settled();
    }

    test('takes it back with the position', () async {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      expect(session.valueOf(siteAltitudeField), 1800);

      fill.undo();

      expect(session.valueOf(siteLocationField), isNull);
      expect(session.valueOf(siteAltitudeField), isNull);
      expect(session.changedCardIds, isEmpty);
    });

    test('keeps one the diver has changed since', () async {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      session.set(siteAltitudeField, 5.0);

      fill.undo();

      expect(session.valueOf(siteAltitudeField), 5);
    });

    test('keeps one the site had before the fill', () async {
      final session = sittingOn(
        const DiveSite(id: 's1', name: '', altitude: 10),
      );
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);

      fill.undo();

      expect(session.valueOf(siteAltitudeField), 10);
    });

    test('keeps one found for the same place before the fill', () async {
      final session = sittingOn(empty);
      moveSiteTo(session, _at);
      await altitudeArrives(session, 900);
      session.set(siteLocationField, null);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      expect(session.valueOf(siteAltitudeField), 900);

      fill.undo();

      expect(session.valueOf(siteAltitudeField), 900);
    });

    test('takes it back when the diver has moved the site since', () async {
      const elsewhere = GeoPoint(10.1166, 99.8119);
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      // The diver's own position: no altitude is looked up for it, since
      // the field is not empty.
      moveSiteTo(session, elsewhere);
      await altitudeArrives(session, 12);
      expect(session.valueOf(siteAltitudeField), 1800);

      fill.undo();

      // The position is theirs and stays. The altitude was SSI's place's.
      expect(session.valueOf(siteLocationField), elsewhere);
      expect(session.valueOf(siteAltitudeField), isNull);
    });

    test('keeps one the diver set after moving the site', () async {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      moveSiteTo(session, const GeoPoint(10.1166, 99.8119));
      session.set(siteAltitudeField, 3.0);

      fill.undo();

      expect(session.valueOf(siteAltitudeField), 3);
    });

    test('keeps it for a site moved away and back again', () async {
      final session = sittingOn(empty);
      final fill = fillSiteFromSsi(session, _ssi, place: _place);
      await altitudeArrives(session, 1800);
      moveSiteTo(session, const GeoPoint(10.1166, 99.8119));
      moveSiteTo(session, _at);

      fill.undo();

      expect(session.valueOf(siteLocationField), _at);
      expect(session.valueOf(siteAltitudeField), 1800);
    });

    test(
      'keeps it while the position stays for half-typed coordinates',
      () async {
        final session = sittingOn(empty);
        final fill = fillSiteFromSsi(session, _ssi, place: _place);
        await altitudeArrives(session, 1800);
        rememberSiteHalfTypedCoordinates(session, true);

        fill.undo();

        expect(session.valueOf(siteLocationField), _at);
        expect(session.valueOf(siteAltitudeField), 1800);
      },
    );
  });

  testWidgets('the coordinate rows say when they hold half a position', (
    tester,
  ) async {
    final harness = await pumpSiteEditor(
      tester,
      empty,
      (session) => SiteCoordinateRows(
        session: session,
        format: CoordinateFormat.decimalDegrees,
      ),
    );
    expect(siteTakesSsiPosition(harness.session), isTrue);

    await tester.enterText(find.byType(TextField).at(0), '12');
    await tester.pump();
    expect(siteTakesSsiPosition(harness.session), isFalse);

    await tester.enterText(find.byType(TextField).at(0), '');
    await tester.pump();
    expect(siteTakesSsiPosition(harness.session), isTrue);
  });
}
