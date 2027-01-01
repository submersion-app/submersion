import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';

void main() {
  group('widenedSearchSpans', () {
    test('a diver who dives daily gets searches of a week or less, each '
        'starting where the last ended', () {
      // A dive at 10:00 every day for 60 days: widened by 14 h each side,
      // every day overlaps the next.
      final spans = [
        for (var day = 0; day < 60; day++)
          (
            start: DateTime.utc(2026, 1, 1, 9, 30).add(Duration(days: day)),
            end: DateTime.utc(2026, 1, 1, 12).add(Duration(days: day)),
          ),
      ];

      final searches = ImmichScanService.widenedSearchSpans(spans);

      expect(searches.length, greaterThan(1));
      for (final search in searches) {
        expect(
          search.end.difference(search.start),
          lessThanOrEqualTo(ImmichScanService.maxSearchSpan),
        );
      }
      for (var i = 1; i < searches.length; i++) {
        expect(searches[i].start, searches[i - 1].end);
      }
      expect(searches.first.start, DateTime.utc(2025, 12, 31, 19, 30));
      expect(searches.last.end, DateTime.utc(2026, 3, 2, 2));
    });

    // Dives back to back for weeks (a liveaboard, a long cave push logged
    // as one) merge into one long window: no search may pass the limit.
    test('one span longer than the limit is searched in parts', () {
      final searches = ImmichScanService.widenedSearchSpans([
        (start: DateTime.utc(2026, 1, 1), end: DateTime.utc(2026, 1, 30)),
      ]);

      expect(searches.length, greaterThan(1));
      for (final search in searches) {
        expect(
          search.end.difference(search.start),
          lessThanOrEqualTo(ImmichScanService.maxSearchSpan),
        );
      }
      for (var i = 1; i < searches.length; i++) {
        expect(searches[i].start, searches[i - 1].end);
      }
      expect(searches.first.start, DateTime.utc(2025, 12, 31, 10));
      expect(searches.last.end, DateTime.utc(2026, 1, 30, 14));
    });

    test('a span inside the last one adds no search', () {
      final searches = ImmichScanService.widenedSearchSpans([
        (start: DateTime.utc(2026, 1, 1, 9), end: DateTime.utc(2026, 1, 2)),
        (
          start: DateTime.utc(2026, 1, 1, 10),
          end: DateTime.utc(2026, 1, 1, 11),
        ),
      ]);

      expect(searches, [
        (
          start: DateTime.utc(2025, 12, 31, 19),
          end: DateTime.utc(2026, 1, 2, 14),
        ),
      ]);
    });
  });

  group('pollRange', () {
    test('ends at the wall clock now, as dive times are stored', () {
      // 15:00 here, whatever the zone: a dive logged at 14:00 is stored as
      // 14:00 UTC and must fall inside.
      final range = ConnectorScanCore.pollRange(
        DateTime(2026, 12, 11, 15),
        const Duration(days: 90),
      );

      expect(range.end, DateTime.utc(2026, 12, 11, 15));
      expect(range.start, DateTime.utc(2026, 9, 12, 15));
    });

    test('reads a UTC instant as this device\'s wall clock', () {
      final instant = DateTime.utc(2026, 12, 11, 4);
      final local = instant.toLocal();

      final range = ConnectorScanCore.pollRange(instant, Duration.zero);

      expect(
        range.end,
        DateTime.utc(
          local.year,
          local.month,
          local.day,
          local.hour,
          local.minute,
        ),
      );
    });
  });
}
