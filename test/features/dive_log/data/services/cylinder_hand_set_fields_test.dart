import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';

/// Each cylinder value the diver can set by hand leaves exactly its own
/// columns out of a write (issue #5057).
void main() {
  const write = DiveTanksCompanion(
    o2Percent: Value(18.0),
    hePercent: Value(45.0),
    startPressure: Value(220.0),
    endPressure: Value(110.0),
    volume: Value(11.1),
  );

  Set<String> present(DiveTanksCompanion c) => {
    if (c.o2Percent.present) 'o2',
    if (c.hePercent.present) 'he',
    if (c.startPressure.present) 'start',
    if (c.endPressure.present) 'end',
    if (c.volume.present) 'volume',
  };

  test('each field leaves out only its own columns', () {
    expect(
      {
        for (final field in CylinderHandSetField.values)
          field: present(field.leaveOut(write)),
      },
      {
        CylinderHandSetField.gasMix: {'start', 'end', 'volume'},
        CylinderHandSetField.startPressure: {'o2', 'he', 'end', 'volume'},
        CylinderHandSetField.endPressure: {'o2', 'he', 'start', 'volume'},
        CylinderHandSetField.volume: {'o2', 'he', 'start', 'end'},
      },
    );
  });

  test('a key a newer peer wrote is not a field this version knows', () {
    expect(CylinderHandSetField.fromKey('volume'), CylinderHandSetField.volume);
    expect(CylinderHandSetField.fromKey('valveSerial'), isNull);
    expect(cylinderHandSetFieldsOf({'gasMix', 'valveSerial'}), {
      CylinderHandSetField.gasMix,
    });
  });
}
