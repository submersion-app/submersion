import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/tank_assignment_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank _tank({
  required String id,
  required int order,
  TankRole role = TankRole.backGas,
  double o2 = 21.0,
  String? computerId,
  List<String>? sharedComputerIds,
}) => domain.DiveTank(
  id: id,
  volume: 11,
  gasMix: domain.GasMix(o2: o2, he: 0),
  order: order,
  role: role,
  computerId: computerId,
  sharedComputerIds: sharedComputerIds,
);

GasSwitch _sw({
  required String id,
  required int t,
  required String tankId,
  String? computerId,
}) => GasSwitch(
  id: id,
  diveId: 'd1',
  timestamp: t,
  tankId: tankId,
  computerId: computerId,
  createdAt: DateTime.utc(2026, 12, 22),
);

/// One sample every 10 s from [from] to [to] (inclusive), falling linearly
/// from [startBar] to [endBar].
List<QualityPressureSample> _ramp(
  int from,
  int to,
  double startBar,
  double endBar,
) => [
  for (var t = from; t <= to; t += 10)
    QualityPressureSample(
      t: t,
      bar: startBar - (startBar - endBar) * (t - from) / (to - from),
    ),
];

/// Issue #6023: on a dive logged by two computers, a cylinder's pressure
/// drop is judged against the gas switches of the computers that logged it,
/// never against another computer's. Divers rarely switch both computers at
/// the same second, so one timeline built from both made a stage in use
/// look idle.
void main() {
  const det = TankAssignmentDetector();
  const teric = 'teric';
  const ratio = 'ratio';

  test('version is 7: the idle check reads each computer\'s own switches', () {
    expect(det.version, 7);
  });

  List<domain.DiveTank> tericAndRatioTanks({bool ratioFirst = false}) => [
    _tank(id: 'bgT', order: ratioFirst ? 2 : 0, computerId: teric),
    _tank(
      id: 'stT',
      order: ratioFirst ? 3 : 1,
      role: TankRole.stage,
      o2: 50,
      computerId: teric,
    ),
    _tank(id: 'bgR', order: ratioFirst ? 0 : 2, computerId: ratio),
    _tank(
      id: 'stR',
      order: ratioFirst ? 1 : 3,
      role: TankRole.stage,
      o2: 50,
      computerId: ratio,
    ),
  ];

  test('a Teric stage switched to 21 s before the Ratio is not flagged', () {
    // Only the Teric has transmitters: back gas 200 -> 120 bar until the
    // switch at 1604 s, then the stage 200 -> 150 bar to the end. The Ratio
    // switches to its own stage at 1625 s, which used to make the Teric's
    // stage idle for all but 21 s of its 50 bar.
    final ctx = makeContext(
      dive: makeTestDive(tanks: tericAndRatioTanks()),
      pressures: {
        'bgT': [..._ramp(0, 1600, 200, 120), ..._ramp(1610, 3000, 120, 120)],
        'stT': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gT', t: 1604, tankId: 'stT', computerId: teric),
        _sw(id: 'gR', t: 1625, tankId: 'stR', computerId: ratio),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('the second computer\'s back gas sorting first does not make the '
      'first computer\'s back gas idle', () {
    // The dive starts on the back gas by role, and with the Ratio's back
    // gas ordered first, one timeline started every computer on it.
    final ctx = makeContext(
      dive: makeTestDive(tanks: tericAndRatioTanks(ratioFirst: true)),
      pressures: {
        'bgT': [..._ramp(0, 1600, 200, 120), ..._ramp(1610, 3000, 120, 120)],
        'stT': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gT', t: 1604, tankId: 'stT', computerId: teric),
        _sw(id: 'gR', t: 1625, tankId: 'stR', computerId: ratio),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a cylinder shared by two computers is in use when either is on it', () {
    // One stage row, owned by the Ratio and shared with the Teric, whose
    // transmitter gives its pressure. The Teric switched at 1604 s; the
    // Ratio only at 2700 s, so its own
    // switches alone would call most of the drop idle.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bgT', order: 0, computerId: teric),
          _tank(id: 'bgR', order: 1, computerId: ratio),
          _tank(
            id: 'st',
            order: 2,
            role: TankRole.stage,
            o2: 50,
            computerId: ratio,
            sharedComputerIds: const [teric],
          ),
        ],
      ),
      pressures: {
        'st': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gT', t: 1604, tankId: 'st', computerId: teric),
        _sw(id: 'gR', t: 2700, tankId: 'st', computerId: ratio),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a stage that drains while its own computer is on the back gas is '
      'still flagged', () {
    // The Teric's stage loses 50 bar before the Teric switches to it at
    // 2800 s. The Ratio's early switch to its own stage changes nothing.
    final ctx = makeContext(
      dive: makeTestDive(tanks: tericAndRatioTanks()),
      pressures: {
        'stT': [..._ramp(0, 1000, 200, 200), ..._ramp(1010, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 1000, tankId: 'stR', computerId: ratio),
        _sw(id: 'gT', t: 2800, tankId: 'stT', computerId: teric),
      ],
    );
    final findings = det.detect(ctx);
    expect(findings, hasLength(1));
    expect(findings.single.params['tankId'], 'stT');
    expect(findings.single.computerId, teric);
  });

  test('switches with no computer still apply to every computer', () {
    // A manual switch belongs to the whole dive: the Teric's stage is in use
    // from it on, so its drop is not idle.
    final ctx = makeContext(
      dive: makeTestDive(tanks: tericAndRatioTanks()),
      pressures: {
        'stT': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 1000, tankId: 'stR', computerId: ratio),
        _sw(id: 'gM', t: 1604, tankId: 'stT'),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });
}
