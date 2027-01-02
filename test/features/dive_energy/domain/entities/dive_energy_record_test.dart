import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';

void main() {
  test('copyWith preserves all fields and Equatable compares them', () {
    final createdAt = DateTime(2026, 1, 1);
    final updatedAt = DateTime(2026, 1, 2);
    final record = DiveEnergyRecord(
      id: 'energy-1',
      diveId: 'dive-1',
      candidateKey: 'manual',
      activeKilocalories: 240,
      provenance: DiveEnergyProvenance.manual,
      method: 'logbook',
      algorithmVersion: 'manual-v1',
      inputs: const {'source': 'user'},
      parameters: const {'reason': 'correction'},
      sourceId: 'source-1',
      sourceName: 'Apple Watch',
      createdAt: createdAt,
      updatedAt: updatedAt,
    );

    expect(record.copyWith(), record);
    expect(record.copyWith(activeKilocalories: 250), isNot(record));
    expect(record.copyWith().sourceName, 'Apple Watch');
  });
}
