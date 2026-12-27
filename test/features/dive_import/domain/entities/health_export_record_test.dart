import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';

void main() {
  test('copyWith replaces only what it is given', () {
    final record = HealthExportRecord(
      diveId: 'd1',
      workoutUuid: 'w1',
      syncVersion: 1,
      exportedAt: DateTime.utc(2024),
    );

    final copy = record.copyWith(workoutUuid: 'w2', syncVersion: 2);

    expect(copy.workoutUuid, 'w2');
    expect(copy.syncVersion, 2);
    expect(copy.diveId, 'd1');
    expect(copy.exportedAt, DateTime.utc(2024));
    expect(record.copyWith(), record);
  });

  test('keeps the diver it was saved for, across a round trip', () {
    final record = HealthExportRecord(
      diveId: 'd1',
      workoutUuid: 'w1',
      syncVersion: 1,
      exportedAt: DateTime.utc(2024),
      diverId: 'ann',
      energyRevision: 'weight:w:2',
      workoutVersion: 3,
    );

    expect(HealthExportRecord.fromJson('d1', record.toJson()), record);
    expect(record.copyWith(syncVersion: 2).diverId, 'ann');
  });

  test('reads an entry saved without a diver', () {
    final record = HealthExportRecord.fromJson('d1', {
      'workoutUuid': 'w1',
      'syncVersion': 1,
      'exportedAt': 0,
    });

    expect(record!.diverId, isNull);
  });
}
