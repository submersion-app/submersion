import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/duplicate_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';

import '../../helpers/quality_test_helpers.dart';

void main() {
  test('only suppresses duplicate matching for non-scuba records', () {
    final entry = DateTime.utc(2026, 1, 1, 10);
    final neighbor = QualityNeighbor(
      id: 'neighbor',
      entryTime: entry.add(const Duration(minutes: 5)),
      maxDepth: 30,
      durationSeconds: 2400,
    );
    final detector = const DuplicateDetector();
    final scuba = makeContext(
      dive: makeTestDive(
        id: 'scuba',
        entry: entry,
        runtime: const Duration(minutes: 40),
        maxDepth: 30,
      ),
      neighbors: [neighbor],
    );
    expect(detector.detect(scuba), hasLength(1));

    for (final mode in [
      DiveMode.freedive,
      DiveMode.snorkeling,
      DiveMode.unspecified,
    ]) {
      final dive = makeTestDive(
        id: mode.name,
        entry: entry,
        runtime: const Duration(minutes: 40),
        maxDepth: 30,
        diveMode: mode,
      );
      final context = makeContext(dive: dive, neighbors: [neighbor]);

      expect(detector.detect(context), isEmpty, reason: mode.name);
    }
  });
}
