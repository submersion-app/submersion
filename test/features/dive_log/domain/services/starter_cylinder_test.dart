import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';

/// The diver's default tank: preset D12, 24 L, 200 bar start (issue #5798).
const _starter = StarterCylinder(
  presetName: 'D12',
  volume: 24,
  workingPressure: 232,
  material: TankMaterial.steel,
  startPressure: 200,
);

/// The cylinder the new-dive form added from [_starter], never edited.
DiveTank _placeholder({String id = 'p', int order = 0}) => DiveTank(
  id: id,
  volume: 24,
  workingPressure: 232,
  startPressure: 200,
  endPressure: 50,
  role: TankRole.backGas,
  material: TankMaterial.steel,
  order: order,
  presetName: 'D12',
);

void main() {
  group('isUntouchedStarterCylinder', () {
    test('the form default the diver never touched is one', () {
      expect(isUntouchedStarterCylinder(_placeholder(), _starter), isTrue);
    });

    test('the preset name compares without case', () {
      final tank = _placeholder().copyWith(presetName: 'd12');
      expect(isUntouchedStarterCylinder(tank, _starter), isTrue);
    });

    test('a starter with no preset takes the default volume', () {
      const bare = StarterCylinder(volume: 11.1, startPressure: 207);
      const tank = DiveTank(
        id: 't',
        volume: 11.1,
        startPressure: 207,
        endPressure: 50,
      );
      expect(isUntouchedStarterCylinder(tank, bare), isTrue);
    });

    test('a merge attributing it to the dive\'s source touches nothing', () {
      final tank = _placeholder().copyWith(sourceId: 'source');
      expect(isUntouchedStarterCylinder(tank, _starter), isTrue);
    });

    final edits = <String, DiveTank Function(DiveTank)>{
      'gas mix': (t) => t.copyWith(gasMix: const GasMix(o2: 32)),
      'start pressure': (t) => t.copyWith(startPressure: 210),
      'end pressure': (t) => t.copyWith(endPressure: 60),
      'volume': (t) => t.copyWith(volume: 12),
      'preset': (t) => t.copyWith(presetName: 'AL80'),
      'role': (t) => t.copyWith(role: TankRole.diluent),
      'name': (t) => t.copyWith(name: 'Twinset'),
      'hand-set marks': (t) => t.copyWith(handSetFields: '["volume"]'),
      'computer': (t) => t.copyWith(computerId: 'perdix'),
      'source index': (t) => t.copyWith(sourceTankIndex: 0),
      'computers that logged it': (t) =>
          t.copyWith(sharedComputerIds: const ['teric']),
      'transmitter': (t) => t.copyWith(transmitterSerial: '123456'),
      'gear link': (t) => t.copyWith(equipmentId: 'eq'),
      'regulator': (t) => t.copyWith(regulatorEquipmentId: 'reg'),
      'trip slot': (t) => t.copyWith(tripCylinderId: 'slot'),
      'fill card': (t) => t.copyWith(fillCardId: 'card', fillCardFills: 1),
      'passport': (t) => t.copyWith(passportId: 'pass'),
      'surface breathing': (t) =>
          t.copyWith(surfaceBreathingDuration: const Duration(minutes: 5)),
      'pressure series': (t) => t.copyWith(hasPressureSeries: true),
    };
    for (final MapEntry(key: what, value: edit) in edits.entries) {
      test('a cylinder with its $what changed is the diver\'s', () {
        expect(
          isUntouchedStarterCylinder(edit(_placeholder()), _starter),
          isFalse,
        );
      });
    }
  });

  group('isComputerReadCylinder', () {
    test('a download from before v200 counts by its computer alone', () {
      const legacy = DiveTank(id: 'l', computerId: 'perdix');
      expect(isComputerReadCylinder(legacy), isTrue);
    });

    test('a cylinder added by hand does not', () {
      expect(isComputerReadCylinder(_placeholder()), isFalse);
    });
  });

  group('sameCylinderGas', () {
    test('mixes within half a point are one gas', () {
      expect(
        sameCylinderGas(const GasMix(o2: 32), const GasMix(o2: 32.4)),
        isTrue,
      );
      expect(
        sameCylinderGas(const GasMix(o2: 32), const GasMix(o2: 33)),
        isFalse,
      );
    });

    test('99% and 100% oxygen are one gas (Shearwater logs 99%)', () {
      expect(
        sameCylinderGas(const GasMix(o2: 100), const GasMix(o2: 99)),
        isTrue,
      );
      expect(
        sameCylinderGas(const GasMix(o2: 99), const GasMix(o2: 100)),
        isTrue,
      );
    });

    test('oxygen is not widened for any other pair', () {
      expect(
        sameCylinderGas(const GasMix(o2: 98), const GasMix(o2: 100)),
        isFalse,
      );
      expect(
        sameCylinderGas(const GasMix(o2: 99, he: 1), const GasMix(o2: 100)),
        isFalse,
      );
    });
  });

  group('unclaimedStarterCylinders', () {
    final perdix = [
      const GasMix(o2: 50),
      const GasMix(o2: 17, he: 49),
      const GasMix(o2: 18, he: 49),
    ];

    test('a placeholder no recorded gas matches is unclaimed', () {
      final stored = [_placeholder()];
      expect(
        unclaimedStarterCylinders(stored, perdix, _starter).map((t) => t.id),
        ['p'],
      );
    });

    test('a placeholder whose air the computer recorded stays', () {
      final stored = [_placeholder()];
      expect(
        unclaimedStarterCylinders(stored, const [GasMix()], _starter),
        isEmpty,
      );
    });

    test('nothing is unclaimed when the computer recorded no gas', () {
      expect(
        unclaimedStarterCylinders([_placeholder()], const [], _starter),
        isEmpty,
      );
    });

    test('nothing is unclaimed without the diver\'s defaults', () {
      expect(
        unclaimedStarterCylinders([_placeholder()], perdix, null),
        isEmpty,
      );
    });

    test('a cylinder the diver entered stays', () {
      final oxygen = _placeholder(id: 'o2', order: 1).copyWith(
        gasMix: const GasMix(o2: 100),
        volume: 11.1,
        presetName: 'AL80',
        role: TankRole.oxygenSupply,
      );
      expect(
        unclaimedStarterCylinders(
          [_placeholder(), oxygen],
          perdix,
          _starter,
        ).map((t) => t.id),
        ['p'],
      );
    });
  });
}
