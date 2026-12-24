import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';

void main() {
  final date = DateTime.utc(2025, 3, 1, 9);

  group('MapDiveFix', () {
    test('drift is the distance and bearing from entry to exit', () {
      final fix = MapDiveFix(
        diveId: 'd',
        date: date,
        entry: const LatLng(12.0, -68.0),
        exit: const LatLng(12.0, -67.99),
      );
      // 0.01 degrees of longitude at 12 degrees north.
      expect(fix.driftMeters, closeTo(1089, 3));
      expect(fix.driftBearing, 90);
    });

    test('a drift due north is bearing 0, never 360', () {
      final fix = MapDiveFix(
        diveId: 'd',
        date: date,
        entry: const LatLng(12.0, -68.0),
        exit: const LatLng(12.01, -68.0),
      );
      expect(fix.driftBearing, 0);
    });

    test('a drift to the west is bearing 270', () {
      final fix = MapDiveFix(
        diveId: 'd',
        date: date,
        entry: const LatLng(12.0, -68.0),
        exit: const LatLng(12.0, -68.01),
      );
      expect(fix.driftBearing, 270);
    });

    test('drift is null without both fixes', () {
      final entryOnly = MapDiveFix(
        diveId: 'd',
        date: date,
        entry: const LatLng(12, -68),
      );
      expect(entryOnly.driftMeters, isNull);
      expect(entryOnly.driftBearing, isNull);
    });

    test('anchor is the entry, or the exit when there is no entry', () {
      const entry = LatLng(12, -68);
      const exit = LatLng(12.1, -68.1);
      expect(
        MapDiveFix(diveId: 'd', date: date, entry: entry, exit: exit).anchor,
        entry,
      );
      expect(MapDiveFix(diveId: 'd', date: date, exit: exit).anchor, exit);
    });
  });

  group('groupRecordFlags', () {
    MapRecordEntry entry(MapRecordKind kind, LatLng? position) =>
        MapRecordEntry(
          kind: kind,
          diveId: 'd-${kind.name}',
          date: date,
          position: position,
        );

    const blueHole = LatLng(28.57, 34.53);
    const saltPier = LatLng(12.08, -68.28);

    test('records at one position share a flag, in kind order', () {
      final grouped = groupRecordFlags([
        entry(MapRecordKind.first, blueHole),
        entry(MapRecordKind.coldest, saltPier),
        entry(MapRecordKind.deepest, blueHole),
      ]);
      expect(grouped.flags, hasLength(2));
      // The flag whose first record comes first in kind order leads.
      expect(grouped.flags[0].position, blueHole);
      expect(
        [for (final e in grouped.flags[0].entries) e.kind],
        [MapRecordKind.deepest, MapRecordKind.first],
      );
      expect(grouped.flags[1].entries.single.kind, MapRecordKind.coldest);
      expect(grouped.offMap, isEmpty);
    });

    test('a record with no position is listed off the map', () {
      final grouped = groupRecordFlags([
        entry(MapRecordKind.warmest, null),
        entry(MapRecordKind.deepest, blueHole),
        entry(MapRecordKind.coldest, null),
      ]);
      expect(grouped.flags, hasLength(1));
      expect(grouped.offMap, [MapRecordKind.coldest, MapRecordKind.warmest]);
    });

    test('no entries give no flags', () {
      final grouped = groupRecordFlags(const []);
      expect(grouped.flags, isEmpty);
      expect(grouped.offMap, isEmpty);
    });

    test('a flag keeps its key when a record joins it', () {
      final one = groupRecordFlags([entry(MapRecordKind.deepest, blueHole)]);
      final two = groupRecordFlags([
        entry(MapRecordKind.deepest, blueHole),
        entry(MapRecordKind.longest, blueHole),
      ]);
      expect(two.flags.single.key, one.flags.single.key);
    });
  });
}
