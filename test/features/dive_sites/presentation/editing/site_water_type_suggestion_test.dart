import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/sea_area.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_classification_sitting.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_location_rules.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_water_type_suggestion.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';

import 'site_editor_harness.dart';

/// One sea from 0,0 to 10,10.
final _seas = SeaAreaIndex([
  SeaArea(
    name: 'Test Sea',
    minLon: 0,
    minLat: 0,
    maxLon: 10,
    maxLat: 10,
    areaSquareDegrees: 100,
    polygons: [
      SeaAreaPolygon(
        outer: SeaAreaRing(
          Float64List.fromList([0, 0, 10, 0, 10, 10, 0, 10, 0, 0]),
        ),
      ),
    ],
  ),
]);

const _inSea = GeoPoint(5, 5);
const _inland = GeoPoint(47, 8);
const _freshLake = PlaceLookup(
  water: WaterEvidence(type: WaterType.fresh, isSea: false, contained: true),
);

/// The water type suggested in a site's sitting (issue #6387).
void main() {
  final now = DateTime(2026);
  SiteTypeEntity type(String id) =>
      SiteTypeEntity(id: id, name: id, createdAt: now, updatedAt: now);

  Future<SiteEditorHarness> pump(WidgetTester tester, DiveSite site) =>
      pumpSiteEditor(
        tester,
        site,
        (session) => SiteWaterTypeSuggestion(session: session),
        overrides: [seaAreaLoaderProvider.overrideWithValue(() async => _seas)],
        onStart: siteTypesList.loadNone,
      );

  DiveSite site({GeoPoint? at, WaterType? water}) =>
      DiveSite(id: 's1', name: 'A', location: at, waterType: water);

  testWidgets('the sea a site lies in is offered and taken on a tap', (
    tester,
  ) async {
    final harness = await pump(tester, site(at: _inSea));
    expect(find.text('Suggested: Salt Water'), findsOneWidget);
    expect(harness.session.valueOf(siteWaterTypeField), isNull);

    await tester.tap(find.text('Suggested: Salt Water'));
    await tester.pumpAndSettle();
    expect(harness.session.valueOf(siteWaterTypeField), WaterType.salt);
    expect(find.textContaining('Suggested'), findsNothing);
  });

  testWidgets('a recorded water type gets no suggestion', (tester) async {
    await pump(tester, site(at: _inSea, water: WaterType.fresh));
    expect(find.textContaining('Suggested'), findsNothing);
  });

  testWidgets('a site without coordinates gets none', (tester) async {
    await pump(tester, site());
    expect(find.textContaining('Suggested'), findsNothing);
  });

  testWidgets('a lookup offers the lake it found', (tester) async {
    final harness = await pump(tester, site(at: _inland));
    expect(find.textContaining('Suggested'), findsNothing);

    applyPlaceLookup(harness.session, _freshLake, overwrite: false);
    await tester.pumpAndSettle();
    expect(find.text('Suggested: Fresh Water'), findsOneWidget);
  });

  testWidgets('a lookup for a place the site has left is dropped', (
    tester,
  ) async {
    final harness = await pump(tester, site(at: _inland));
    applyPlaceLookup(harness.session, _freshLake, overwrite: false);
    harness.session.set(siteLocationField, _inSea);
    await tester.pumpAndSettle();
    expect(find.text('Suggested: Salt Water'), findsOneWidget);
  });

  testWidgets('a lookup that failed leaves the sea in place', (tester) async {
    final harness = await pump(tester, site(at: _inSea));
    applyPlaceLookup(
      harness.session,
      const PlaceLookup(bodyOfWaterUnknown: true),
      overwrite: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Suggested: Salt Water'), findsOneWidget);
  });

  testWidgets('the suggestion follows the site types', (tester) async {
    final harness = await pump(tester, site(at: _inSea));
    siteTypesList.set(harness.session, [type('quarry')]);
    await tester.pumpAndSettle();
    expect(find.text('Suggested: Fresh Water'), findsOneWidget);

    siteTypesList.set(harness.session, [type('pool')]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Suggested'), findsNothing);
  });
}
