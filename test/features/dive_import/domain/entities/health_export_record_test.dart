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
}
