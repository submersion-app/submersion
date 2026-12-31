import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/tank_assignment_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../helpers/quality_test_helpers.dart';

/// Issue #5810: a sidemount pair, one side on each computer, where the
/// second computer read the first side's transmitter. Its series sits on
/// the other cylinder, which carries its own serial and pressures entered
/// by hand.
void main() {
  const det = TankAssignmentDetector();

  test('v6 rescans for series copied across transmitters', () {
    expect(det.version, greaterThanOrEqualTo(6));
  });

  // The right side's transmitter falls 205 to 74 bar.
  final right = [
    for (var t = 5; t <= 5235; t += 5)
      QualityPressureSample(t: t, bar: 205 - 131 * t / 5235),
  ];
  // The second computer logged the same readings 2 s later, every 10 s.
  final copy = [
    for (var i = 0; i < right.length; i += 2)
      QualityPressureSample(t: right[i].t + 2, bar: right[i].bar),
  ];

  domain.DiveTank side(
    String id, {
    required String computerId,
    required String serial,
    required TankRole role,
    required double end,
    double o2 = 33,
  }) => domain.DiveTank(
    id: id,
    volume: 11.1,
    gasMix: domain.GasMix(o2: o2),
    role: role,
    computerId: computerId,
    transmitterSerial: serial,
    startPressure: 205,
    endPressure: end,
  );

  final rightTank = side(
    'right',
    computerId: 'perdix',
    serial: '277194',
    role: TankRole.sidemountRight,
    end: 74,
  );
  final leftTank = side(
    'left',
    computerId: 'teric',
    serial: '947127',
    role: TankRole.sidemountLeft,
    end: 95,
  );

  List<QualityFinding> detect(
    List<domain.DiveTank> tanks,
    Map<String, List<QualityPressureSample>> pressures,
  ) => det.detect(
    makeContext(
      dive: makeTestDive(tanks: tanks),
      pressures: pressures,
    ),
  );

  QualityFinding stored(Map<String, Object?> params) => QualityFinding(
    id: 'f1',
    diveId: 'd1',
    detectorId: 'tank_assignment',
    detectorVersion: 6,
    category: QualityCategory.tank,
    severity: QualitySeverity.warning,
    status: QualityStatus.open,
    params: params,
    createdAt: DateTime.utc(2026, 12, 18),
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  test('is a copied series, kept on the cylinder whose record it matches', () {
    final f = detect(
      [rightTank, leftTank],
      {'right': right, 'left': copy},
    ).single;

    expect(f.params['copiedSeries'], isTrue);
    expect(f.params['sameTransmitter'], isFalse);
    expect(f.params['keepTankId'], 'right');

    // The copy comes off the left side; neither cylinder, nor its logged
    // pressures, is offered for removal.
    final actions = repairOptionsFor(stored(f.params));
    expect(actions.whereType<RemoveDuplicateCylinderRepair>(), isEmpty);
    expect(actions.whereType<SwapPressureSeriesRepair>(), isEmpty);
    expect(
      [
        for (final r in actions.whereType<RemoveCopiedPressureSeriesRepair>())
          r.tankId,
      ],
      ['left'],
    );
  });

  test('two transmitters breathed in turn are left alone', () {
    // The left side runs about 15 bar behind or ahead as the diver swaps.
    final own = [
      for (final s in copy)
        QualityPressureSample(
          t: s.t,
          bar: s.bar + ((s.t ~/ 600).isEven ? 15 : -15),
        ),
    ];
    expect(
      detect([rightTank, leftTank], {'right': right, 'left': own}),
      isEmpty,
    );
  });

  test('two transmitters a bar apart throughout are left alone', () {
    // Close, but two sensors on one manifold or a diver balancing tightly
    // read like this; only a reading copied across is near exact.
    final close = [
      for (final s in copy) QualityPressureSample(t: s.t, bar: s.bar + 1),
    ];
    expect(
      detect([rightTank, leftTank], {'right': right, 'left': close}),
      isEmpty,
    );
  });

  test('two transmitters on one gas and one role stay two cylinders', () {
    // A manifolded twin set with a transmitter on each post reads one gas:
    // nothing says the curves were copied.
    final a = side(
      'a',
      computerId: 'perdix',
      serial: '277194',
      role: TankRole.backGas,
      end: 74,
    );
    final b = side(
      'b',
      computerId: 'perdix',
      serial: '947127',
      role: TankRole.backGas,
      end: 74,
    );
    expect(detect([a, b], {'a': right, 'b': copy}), isEmpty);
  });

  test('two full bottles never breathed read alike, and are no copy', () {
    final flat = [
      for (var t = 0; t <= 3600; t += 10) QualityPressureSample(t: t, bar: 200),
    ];
    final also = [
      for (final s in flat) QualityPressureSample(t: s.t + 2, bar: 200.2),
    ];
    final ean50 = side(
      'ean50',
      computerId: 'perdix',
      serial: '101',
      role: TankRole.deco,
      end: 200,
      o2: 50,
    );
    final oxygen = side(
      'oxygen',
      computerId: 'perdix',
      serial: '102',
      role: TankRole.deco,
      end: 200,
      o2: 100,
    );
    expect(detect([ean50, oxygen], {'ean50': flat, 'oxygen': also}), isEmpty);
  });

  test('holdsCopiedSeries: two transmitters of two computers', () {
    bool holds({String? serialB = '947127', TankRole? roleB}) =>
        TankAssignmentDetector.holdsCopiedSeries(
          computerIdA: 'perdix',
          computerIdB: 'teric',
          serialA: '277194',
          serialB: serialB,
          mixA: const domain.GasMix(o2: 33),
          mixB: const domain.GasMix(o2: 33),
          roleA: TankRole.sidemountRight,
          roleB: roleB ?? TankRole.sidemountLeft,
        );

    expect(holds(), isTrue);
    // One transmitter is one cylinder; no serial leaves two computers' rows
    // one cylinder listed twice.
    expect(holds(serialB: '277194'), isFalse);
    expect(holds(serialB: null), isFalse);
    // One role and one gas: nothing tells two cylinders apart.
    expect(holds(roleB: TankRole.sidemountRight), isFalse);
  });
}
