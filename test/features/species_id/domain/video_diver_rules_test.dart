import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';

VideoDiverCheck _check({
  String id = 'people-1',
  int version = diverTrackerVersion,
  ScannedRanges? scanned,
}) => VideoDiverCheck(
  mediaId: 'v1',
  peopleDetectorId: id,
  trackerVersion: version,
  durationMs: 10000,
  scanned: scanned ?? ScannedRanges.prefix(10000),
  checkedAt: DateTime.utc(2026, 12, 21),
);

void main() {
  group('needsVideoDiverScan (issue #5887)', () {
    test('nothing is scanned without a diver model', () {
      expect(needsVideoDiverScan(check: null, peopleDetectorId: null), isFalse);
    });

    test('a video never checked needs it', () {
      expect(
        needsVideoDiverScan(check: null, peopleDetectorId: 'people-1'),
        isTrue,
      );
    });

    test('a check with another model needs it again', () {
      expect(
        needsVideoDiverScan(
          check: _check(id: 'people-0'),
          peopleDetectorId: 'people-1',
        ),
        isTrue,
      );
    });

    test('a check with another tracker version needs it again', () {
      expect(
        needsVideoDiverScan(
          check: _check(version: 0),
          peopleDetectorId: 'people-1',
        ),
        isTrue,
      );
    });

    test('a check covering part of the video needs the rest', () {
      expect(
        needsVideoDiverScan(
          check: _check(scanned: ScannedRanges.prefix(5000)),
          peopleDetectorId: 'people-1',
        ),
        isTrue,
      );
    });

    test('a whole check with the same model and version is done', () {
      expect(
        needsVideoDiverScan(check: _check(), peopleDetectorId: 'people-1'),
        isFalse,
      );
    });
  });
}
