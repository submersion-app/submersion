import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/hose_row_values.dart';

/// A row saved as Surface Supply stores no cylinder data, whatever path
/// writes it (issue #5753).
void main() {
  const full = DiveTanksCompanion(
    volume: Value(12),
    workingPressure: Value(232),
    startPressure: Value(200),
    endPressure: Value(50),
    tankMaterial: Value('steel'),
    presetName: Value('hp100'),
    surfaceBreathingDuration: Value(300),
    tripCylinderId: Value('slot'),
    fillCardId: Value('card'),
    fillCardFills: Value(2),
    passportId: Value('pass'),
    twinPassportId: Value('twin'),
    equipmentId: Value('gear'),
    transmitterSerial: Value('123'),
    o2Percent: Value(32),
    tankName: Value('Hose'),
  );

  void expectCleared(DiveTanksCompanion c) {
    expect(c.volume, const Value<double?>(null));
    expect(c.workingPressure, const Value<double?>(null));
    expect(c.startPressure, const Value<double?>(null));
    expect(c.endPressure, const Value<double?>(null));
    expect(c.tankMaterial, const Value<String?>(null));
    expect(c.presetName, const Value<String?>(null));
    expect(c.surfaceBreathingDuration, const Value<int?>(null));
    expect(c.tripCylinderId, const Value<String?>(null));
    expect(c.fillCardId, const Value<String?>(null));
    expect(c.fillCardFills, const Value<int?>(null));
    expect(c.passportId, const Value<String?>(null));
    expect(c.twinPassportId, const Value<String?>(null));
    expect(c.equipmentId, const Value<String?>(null));
    expect(c.transmitterSerial, const Value<String?>(null));
    // The gas and the name are the hose's own.
    expect(c.o2Percent, const Value(32.0));
    expect(c.tankName, const Value<String?>('Hose'));
  }

  test(
    'clears every cylinder column when the role is set to surfaceSupply',
    () {
      expectCleared(
        withHoseRowRule(full.copyWith(tankRole: const Value('surfaceSupply'))),
      );
    },
  );

  test('clears when only the stored role is surfaceSupply', () {
    expectCleared(withHoseRowRule(full, storedRole: 'surfaceSupply'));
  });

  test('a role written now wins over the stored one', () {
    final c = withHoseRowRule(
      full.copyWith(tankRole: const Value('backGas')),
      storedRole: 'surfaceSupply',
    );
    expect(c.volume, const Value<double?>(12));
  });

  test('leaves a back gas write alone', () {
    final values = full.copyWith(tankRole: const Value('backGas'));
    expect(withHoseRowRule(values), same(values));
    expect(withHoseRowRule(full, storedRole: 'backGas'), same(full));
  });
}
