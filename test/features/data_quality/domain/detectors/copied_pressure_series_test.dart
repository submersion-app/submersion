import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/tank_assignment_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank tank({
  String id = 't1',
  double o2 = 21.0,
  int order = 0,
  TankRole role = TankRole.backGas,
}) => domain.DiveTank(
  id: id,
  volume: 12,
  gasMix: domain.GasMix(o2: o2),
  order: order,
  role: role,
);

GasSwitch sw({required String id, required int t, required String tankId}) =>
    GasSwitch(
      id: id,
      diveId: 'd1',
      timestamp: t,
      tankId: tankId,
      createdAt: DateTime.utc(2026, 7, 1),
    );

/// Issues #5607 and #5608: the tank assignment check's start gas and its
/// copied series.
void main() {
  const det = TankAssignmentDetector();

  test('v5 retires the findings of the old start gas and twin rule', () {
    expect(det.version, greaterThanOrEqualTo(5));
  });

  // Issue #5608: an older import attached one transmitter's series to the
  // diluent and the oxygen cylinder of a CCR dive. Both cylinders are real,
  // so the finding names a copied series, not a duplicate cylinder.
  group('copied series across different gases', () {
    final series = [
      for (var t = 0; t <= 1200; t += 10)
        QualityPressureSample(t: t, bar: 200 - t * 0.03),
    ];
    final shifted = [
      for (final s in series) QualityPressureSample(t: s.t + 20, bar: s.bar),
    ];
    domain.DiveTank loopTank(
      String id,
      double o2,
      TankRole role, {
      double? start,
      double? end,
    }) => domain.DiveTank(
      id: id,
      gasMix: domain.GasMix(o2: o2),
      role: role,
      startPressure: start,
      endPressure: end,
    );

    test('is reported as copied, with the gases of both cylinders', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            loopTank('dil', 21, TankRole.diluent),
            loopTank('oxy', 100, TankRole.oxygenSupply),
          ],
        ),
        pressures: {'dil': series, 'oxy': shifted},
      );
      final f = det.detect(ctx).single;
      expect(f.params['copiedSeries'], isTrue);
      expect(f.params['o2PercentA'], 21.0);
      expect(f.params['o2PercentB'], 100.0);
      expect(f.params.containsKey('keepTankId'), isFalse);
    });

    test('names the cylinder whose record matches the series', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            loopTank('dil', 21, TankRole.diluent, start: 190, end: 150),
            loopTank('oxy', 100, TankRole.oxygenSupply, start: 200, end: 164),
          ],
        ),
        pressures: {'dil': series, 'oxy': shifted},
      );
      expect(det.detect(ctx).single.params['keepTankId'], 'oxy');
    });

    test('a cylinder recording fewer values does not look closer for '
        'it', () {
      // The series runs 200 to 164. The diluent records only a start of
      // 200; the oxygen records 206 and 170. Compared on the start alone,
      // they are 6 bar apart: no owner is named.
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            loopTank('dil', 21, TankRole.diluent, start: 200),
            loopTank('oxy', 100, TankRole.oxygenSupply, start: 206, end: 170),
          ],
        ),
        pressures: {'dil': series, 'oxy': shifted},
      );
      expect(det.detect(ctx).single.params.containsKey('keepTankId'), isFalse);
    });

    test('cylinders on the same gas stay a duplicate cylinder', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a'),
            tank(id: 'b', order: 1),
          ],
        ),
        pressures: {'a': series, 'b': series},
      );
      expect(
        det.detect(ctx).single.params.containsKey('copiedSeries'),
        isFalse,
      );
    });
  });

  test('the idle check starts on the back gas, not the first by order', () {
    // Issue #5607: the deco bottle sorts first, the twinset is breathed
    // from the start and switched off at 1200 s. Its drop before the
    // switch is consumption, not a drop while idle.
    final tanks = [
      tank(id: 'deco', o2: 50, role: TankRole.deco),
      tank(id: 'twin', order: 1, role: TankRole.twinSet),
    ];
    final ctx = makeContext(
      dive: makeTestDive(tanks: tanks),
      pressures: {
        'twin': [
          const QualityPressureSample(t: 0, bar: 200),
          const QualityPressureSample(t: 600, bar: 160),
          const QualityPressureSample(t: 1200, bar: 120),
          const QualityPressureSample(t: 2400, bar: 120),
        ],
      },
      gasSwitches: [sw(id: 'gs1', t: 1200, tankId: 'deco')],
    );
    expect(det.detect(ctx), isEmpty);
  });

  // Two computers paired to one transmitter each log the cylinder on the gas
  // they were set to: a backup left on air beside a nitrox primary is still
  // one cylinder listed twice, so the duplicate-cylinder repair stays.
  test('twin tanks of two computers on different gases stay a duplicate '
      'cylinder', () {
    final series = [
      for (var t = 0; t <= 1200; t += 10)
        QualityPressureSample(t: t, bar: 200 - t * 0.03),
    ];
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          const domain.DiveTank(
            id: 'perdix',
            gasMix: domain.GasMix(o2: 32),
            computerId: 'pc-perdix',
          ),
          const domain.DiveTank(
            id: 'teric',
            gasMix: domain.GasMix(o2: 21),
            order: 1,
            computerId: 'pc-teric',
          ),
        ],
      ),
      pressures: {'perdix': series, 'teric': series},
    );
    final f = det.detect(ctx).single;
    expect(f.params.containsKey('copiedSeries'), isFalse);
    expect(f.params.containsKey('keepTankId'), isFalse);
  });

  // One computer's back gas and deco cylinder both on EAN50 are two
  // cylinders: the role tells them apart where the gas cannot, so a shared
  // curve is a copy and neither cylinder is offered for removal.
  test('one computer\'s cylinders of one gas but different roles hold a '
      'copy', () {
    final series = [
      for (var t = 0; t <= 1200; t += 10)
        QualityPressureSample(t: t, bar: 200 - t * 0.03),
    ];
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', o2: 50),
          tank(id: 'deco', o2: 50, order: 1, role: TankRole.deco),
        ],
      ),
      pressures: {'back': series, 'deco': series},
    );
    final f = det.detect(ctx).single;
    expect(f.params['copiedSeries'], isTrue);
    expect(f.params['roleB'], 'deco');

    final finding = QualityFinding(
      id: 'f1',
      diveId: 'd1',
      detectorId: 'tank_assignment',
      detectorVersion: 5,
      category: QualityCategory.tank,
      severity: QualitySeverity.warning,
      status: QualityStatus.open,
      params: f.params,
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 1),
    );
    final actions = repairOptionsFor(finding);
    expect(actions.whereType<RemoveDuplicateCylinderRepair>(), isEmpty);
    // Both on EAN50, so each removal names its cylinder by role.
    expect(
      {
        for (final r in actions.whereType<RemoveCopiedPressureSeriesRepair>())
          r.role,
      },
      {'backGas', 'deco'},
    );
  });

  // Back gas and twin set describe one back-mounted cylinder, and a role
  // read off a transmitter's name is a guess: neither tells two cylinders
  // apart, so one cylinder listed twice keeps its duplicate repair.
  test('a back gas and twin set pair, or a name-read role, stays a '
      'duplicate cylinder', () {
    final series = [
      for (var t = 0; t <= 1200; t += 10)
        QualityPressureSample(t: t, bar: 200 - t * 0.03),
    ];
    Map<String, Object?> paramsFor(List<domain.DiveTank> tanks) => det
        .detect(
          makeContext(
            dive: makeTestDive(tanks: tanks),
            pressures: {tanks[0].id: series, tanks[1].id: series},
          ),
        )
        .single
        .params;

    expect(
      paramsFor([
        tank(id: 'a'),
        tank(id: 'b', order: 1, role: TankRole.twinSet),
      ]).containsKey('copiedSeries'),
      isFalse,
    );
    expect(
      paramsFor([
        tank(id: 'a'),
        tank(
          id: 'b',
          order: 1,
          role: TankRole.deco,
        ).copyWith(roleSource: TankRoleSource.transmitterName),
      ]).containsKey('copiedSeries'),
      isFalse,
    );
  });

  // A short shared stretch followed by readings of the cylinder's own is
  // not a copy the repair would delete, so its removal is not offered.
  test('only a cylinder whose whole series repeats the other is offered', () {
    final shared = [
      for (var t = 0; t <= 200; t += 10)
        QualityPressureSample(t: t, bar: 200 - t * 0.03),
    ];
    final ownTail = [
      for (var t = 210; t <= 1200; t += 10)
        QualityPressureSample(t: t, bar: 150 - t * 0.01),
    ];
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'a'),
          tank(id: 'b', o2: 50, order: 1, role: TankRole.deco),
        ],
      ),
      pressures: {
        'a': [...shared, ...ownTail],
        'b': shared,
      },
    );
    final f = det.detect(ctx).single;
    expect(f.params['copiedSeries'], isTrue);
    expect(f.params['removableA'], isFalse);
    expect(f.params['removableB'], isTrue);

    final actions = repairOptionsFor(
      QualityFinding(
        id: 'f1',
        diveId: 'd1',
        detectorId: 'tank_assignment',
        detectorVersion: 5,
        category: QualityCategory.tank,
        severity: QualitySeverity.warning,
        status: QualityStatus.open,
        params: f.params,
        createdAt: DateTime.utc(2026, 7, 1),
        updatedAt: DateTime.utc(2026, 7, 1),
      ),
    );
    expect(
      [
        for (final r in actions.whereType<RemoveCopiedPressureSeriesRepair>())
          r.tankId,
      ],
      ['b'],
    );
  });
}
