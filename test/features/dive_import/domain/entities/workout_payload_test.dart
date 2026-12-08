import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';

void main() {
  final payload = WorkoutPayload(
    diveId: 'd1',
    start: DateTime.utc(2024, 6, 1, 10),
    end: DateTime.utc(2024, 6, 1, 11),
    syncVersion: 1,
    depth: const [WorkoutSample(0, 1)],
  );

  test('WorkoutPayload.copyWith replaces only what it is given', () {
    final copy = payload.copyWith(
      syncVersion: 2,
      heartRate: const [WorkoutSample(5, 80)],
    );

    expect(copy.syncVersion, 2);
    expect(copy.heartRate, const [WorkoutSample(5, 80)]);
    expect(copy.diveId, 'd1');
    expect(copy.depth, payload.depth);
    expect(payload.copyWith(), payload);
  });

  test('WorkoutSample.copyWith replaces only what it is given', () {
    const sample = WorkoutSample(10, 2.5);

    expect(sample.copyWith(value: 3), const WorkoutSample(10, 3));
    expect(sample.copyWith(offsetSeconds: 11), const WorkoutSample(11, 2.5));
  });
}
