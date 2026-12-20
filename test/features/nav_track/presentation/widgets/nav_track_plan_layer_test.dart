import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_plan_layer.dart';

SeacraftEncPlan _plan({
  String name = 'Reef_Tour',
  GeoPoint? origin = const GeoPoint(47.1, 8.3),
  double north = 40,
}) => SeacraftEncPlan(
  name: name,
  origin: origin,
  waypoints: [
    SeacraftEncWaypoint(north: north, east: 30, name: 'Buoy'),
    const SeacraftEncWaypoint(north: 80, east: 0),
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
}
