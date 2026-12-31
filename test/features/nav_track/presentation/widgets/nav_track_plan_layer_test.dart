import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_plan_layer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

SeacraftEncPlan _plan({
  String name = 'Reef_Tour',
  GeoPoint? origin = const GeoPoint(47.1, 8.3),
  double north = 40,
}) => SeacraftEncPlan(
  name: name,
  origin: origin,
  waypoints: [
    SeacraftEncWaypoint(number: 1, north: north, east: 30, name: 'Buoy'),
    const SeacraftEncWaypoint(number: 2, north: 80, east: 0),
  ],
);

void main() {
  group('navTrackPlanGeometryKey', () {
    test('is the same for two reads of the same plan, so re-reading the '
        'console file leaves the map\'s framing alone', () {
      expect(
        navTrackPlanGeometryKey(_plan()),
        navTrackPlanGeometryKey(_plan()),
      );
    });

    test('ignores what does not move the course, such as its name', () {
      expect(
        navTrackPlanGeometryKey(_plan(name: 'Other')),
        navTrackPlanGeometryKey(_plan()),
      );
    });

    test('changes when the start point or a waypoint moves', () {
      final key = navTrackPlanGeometryKey(_plan());
      expect(
        navTrackPlanGeometryKey(_plan(origin: const GeoPoint(47.2, 8.3))),
        isNot(key),
      );
      expect(navTrackPlanGeometryKey(_plan(north: 41)), isNot(key));
      expect(navTrackPlanGeometryKey(_plan(origin: null)), isNot(key));
    });
  });

  group('NavTrackPlanMarkerLayer', () {
    testWidgets('keeps a three-digit waypoint number inside its mark', (
      tester,
    ) async {
      // A hundred waypoints a metre apart, all in view.
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(47.1, 8.3),
                initialZoom: 16,
              ),
              children: [
                NavTrackPlanMarkerLayer(
                  plan: SeacraftEncPlan(
                    origin: const GeoPoint(47.1, 8.3),
                    waypoints: [
                      for (var i = 0; i < 100; i++)
                        SeacraftEncWaypoint(
                          number: i + 1,
                          north: i.toDouble(),
                          east: 0,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final label = find.text('100');
      final mark = tester.getRect(
        find.ancestor(of: label, matching: find.byType(Container)).first,
      );
      final number = tester.getRect(label);
      // A wrapped number would stand two or three lines tall, past the
      // mark's edges.
      expect(mark.inflate(0.5).contains(number.topLeft), isTrue);
      expect(mark.inflate(0.5).contains(number.bottomRight), isTrue);
    });
  });
}
