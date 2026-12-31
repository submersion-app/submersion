import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector_registry.dart';
import 'package:submersion/features/data_quality/domain/detectors/starter_cylinder_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';

import '../../helpers/quality_test_helpers.dart';

const _starter = StarterCylinder(
  presetName: 'D12',
  volume: 24,
  workingPressure: 232,
  material: TankMaterial.steel,
  startPressure: 200,
);

/// The new-dive form's cylinder, never edited, attributed to the dive's
/// source by a merge.
const _placeholder = domain.DiveTank(
  id: 'placeholder',
  volume: 24,
  workingPressure: 232,
  startPressure: 200,
  endPressure: 50,
  material: TankMaterial.steel,
  presetName: 'D12',
  sourceId: 'source',
);

domain.DiveTank _read(String id, {required int index, double o2 = 21}) =>
    domain.DiveTank(
      id: id,
      gasMix: domain.GasMix(o2: o2, he: o2 < 21 ? 49 : 0),
      order: index + 1,
      computerId: 'perdix',
      sourceTankIndex: index,
    );

/// Issue #5798: a placeholder an earlier merge kept beside the computer's
/// cylinders.
void main() {
  const det = StarterCylinderDetector();

  test('is registered as a cylinder check', () {
    expect(kQualityDetectors.map((d) => d.id), contains(det.id));
    expect(det.category, QualityCategory.tank);
  });

  test('flags the placeholder the computers recorded no gas for', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _placeholder,
          _read('ean50', index: 0, o2: 50),
          _read('diluent', index: 1, o2: 18),
        ],
      ),
      starterCylinder: _starter,
    );

    final finding = det.detect(ctx).single;

    expect(finding.severity, QualitySeverity.warning);
    expect(finding.params, {'tankId': 'placeholder', 'tankPosition': 0});
  });

  test('a cylinder the diver switched onto is theirs', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_placeholder, _read('ean50', index: 0, o2: 50)],
      ),
      gasSwitches: [
        GasSwitch(
          id: 'gs1',
          diveId: 'd1',
          timestamp: 1800,
          tankId: 'placeholder',
          createdAt: DateTime.utc(2026),
        ),
      ],
      starterCylinder: _starter,
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that recorded air keeps it', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: [_placeholder, _read('air', index: 0)]),
      starterCylinder: _starter,
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a hand-logged dive with no computer cylinder is left alone', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: [_placeholder]),
      starterCylinder: _starter,
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('nothing is flagged without the diver\'s defaults', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_placeholder, _read('ean50', index: 0, o2: 50)],
      ),
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a cylinder the diver edited is theirs', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _placeholder.copyWith(endPressure: 70),
          _read('ean50', index: 0, o2: 50),
        ],
      ),
      starterCylinder: _starter,
    );
    expect(det.detect(ctx), isEmpty);
  });
}
