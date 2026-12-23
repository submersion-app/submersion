import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/tank_assignment_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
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

DiveDataSource _source({
  required String id,
  String? computerId,
  bool isPrimary = false,
}) => DiveDataSource(
  id: id,
  diveId: 'd1',
  computerId: computerId,
  isPrimary: isPrimary,
  importedAt: DateTime.utc(2026, 12, 22),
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
    // transmitter gives its pressure. The Teric switched at 1604 s. The
    // Ratio logged its back gas at 1650 s and the stage only at 2700 s, so
    // its own switches, or both computers' in one timeline, would call most
    // of the drop idle.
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
        _sw(id: 'gR1', t: 1650, tankId: 'bgR', computerId: ratio),
        _sw(id: 'gR2', t: 2700, tankId: 'st', computerId: ratio),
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

  // A file import or a hand-logged dive names no computer, so neither its
  // cylinders nor its switches do.
  List<domain.DiveTank> importedAndRatioTanks() => [
    _tank(id: 'bg', order: 0),
    _tank(id: 'st', order: 1, role: TankRole.stage, o2: 50),
    _tank(id: 'bgR', order: 2, computerId: ratio),
    _tank(id: 'stR', order: 3, role: TankRole.stage, o2: 50, computerId: ratio),
  ];
  final importedAndRatioSources = [
    _source(id: 'import', isPrimary: true),
    _source(id: 'download', computerId: ratio),
  ];

  test('a stage no computer owns is not idle once another computer '
      'switches', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: importedAndRatioTanks()),
      sources: importedAndRatioSources,
      pressures: {
        'bg': [..._ramp(0, 1600, 200, 120), ..._ramp(1610, 3000, 120, 120)],
        'st': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'g', t: 1604, tankId: 'st'),
        _sw(id: 'gR', t: 1625, tankId: 'stR', computerId: ratio),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a stage no computer owns that drains before any switch to it is '
      'still flagged', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: importedAndRatioTanks()),
      sources: importedAndRatioSources,
      pressures: {
        'st': [..._ramp(0, 1000, 200, 200), ..._ramp(1010, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 1000, tankId: 'stR', computerId: ratio),
        _sw(id: 'g', t: 2800, tankId: 'st'),
      ],
    );
    expect(det.detect(ctx).single.params['tankId'], 'st');
  });

  test('a computer\'s switch to its suit bottle counts against its own '
      'cylinder', () {
    // The bottle's air matches both back gases. The Teric's switch to it
    // must land on the Teric's, not on the Ratio's, which sorts first.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bgR', order: 0, computerId: ratio),
          _tank(id: 'bgT', order: 1, computerId: teric),
          _tank(
            id: 'suit',
            order: 2,
            role: TankRole.suitInflation,
            computerId: teric,
          ),
        ],
      ),
      pressures: {'bgT': _ramp(0, 3000, 200, 100)},
      gasSwitches: [_sw(id: 'gT', t: 300, tankId: 'suit', computerId: teric)],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that logged no switches is not judged by another\'s', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: tericAndRatioTanks()),
      pressures: {
        'stT': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [_sw(id: 'gR', t: 1625, tankId: 'stR', computerId: ratio)],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that logged only a stage does not start the dive on it', () {
    // The shared back gas belongs to the Teric and its sharing was never
    // recorded, so the stage is the only cylinder the Ratio is known to use.
    // It drains 500 to 1500 s, before the Ratio switches to it at 1600 s.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bg', order: 0, computerId: teric),
          _tank(
            id: 'stR',
            order: 1,
            role: TankRole.stage,
            o2: 50,
            computerId: ratio,
          ),
        ],
      ),
      pressures: {
        'stR': [..._ramp(0, 500, 200, 200), ..._ramp(510, 1500, 200, 150)],
      },
      gasSwitches: [_sw(id: 'gR', t: 1600, tankId: 'stR', computerId: ratio)],
    );
    expect(det.detect(ctx).single.params['tankId'], 'stR');
  });

  test('a computer that names its stage at the start does start on it', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bg', order: 0, computerId: teric),
          _tank(
            id: 'stR',
            order: 1,
            role: TankRole.stage,
            o2: 50,
            computerId: ratio,
          ),
        ],
      ),
      pressures: {'stR': _ramp(0, 1500, 200, 150)},
      gasSwitches: [_sw(id: 'gR', t: 10, tankId: 'stR', computerId: ratio)],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that switched to a cylinder counts even where its sharing '
      'was not recorded', () {
    // One stage row, the Teric's. The Ratio switched to it at 1604 s and the
    // Teric only at 2700 s, but nothing lists the Ratio as sharing it: a
    // dive consolidated before sharing was stored, or a list naming an entry
    // the diver has since merged into another.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bgT', order: 0, computerId: teric),
          _tank(
            id: 'st',
            order: 1,
            role: TankRole.stage,
            o2: 50,
            computerId: teric,
            sharedComputerIds: const ['merged-away'],
          ),
          _tank(id: 'bgR', order: 2, computerId: ratio),
        ],
      ),
      pressures: {
        'st': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 1604, tankId: 'st', computerId: ratio),
        _sw(id: 'gT', t: 2700, tankId: 'st', computerId: teric),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that never left its starting gas does not vouch for a '
      'shared cylinder', () {
    // A backup left on the back gas logs only the gas it started on. The
    // Teric was on its stage from 1604 s, so the 50 bar the shared back gas
    // loses after that is idle.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(
            id: 'bg',
            order: 0,
            computerId: teric,
            sharedComputerIds: const [ratio],
          ),
          _tank(
            id: 'stT',
            order: 1,
            role: TankRole.stage,
            o2: 50,
            computerId: teric,
          ),
        ],
      ),
      pressures: {
        'bg': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 0, tankId: 'bg', computerId: ratio),
        _sw(id: 'gT', t: 1604, tankId: 'stT', computerId: teric),
      ],
    );
    expect(det.detect(ctx).single.params['tankId'], 'bg');
  });

  test('a computer\'s return logged on its suit bottle lands on a cylinder it '
      'switched to, even where sharing was not recorded', () {
    // The air stage is the Teric's row and nothing lists the Ratio as sharing
    // it, but the Ratio switched to it at 1000 s. It went back to its nitrox
    // at 1500 s and to the stage at 1604 s, logged on the air suit bottle:
    // the stage is the only air the Ratio breathes.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bgR', order: 0, o2: 32, computerId: ratio),
          _tank(id: 'st', order: 1, role: TankRole.stage, computerId: teric),
          _tank(
            id: 'suit',
            order: 2,
            role: TankRole.suitInflation,
            computerId: ratio,
          ),
        ],
      ),
      pressures: {
        'st': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'g1', t: 1000, tankId: 'st', computerId: ratio),
        _sw(id: 'g2', t: 1500, tankId: 'bgR', computerId: ratio),
        _sw(id: 'g3', t: 1604, tankId: 'suit', computerId: ratio),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that later switches to another\'s back gas still starts on '
      'its own', () {
    // The Teric's back gas sorts first and the Ratio switches to it at
    // 2000 s, with no sharing recorded. The Ratio breathed its own until then.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bgT', order: 0, computerId: teric),
          _tank(id: 'bgR', order: 1, computerId: ratio),
        ],
      ),
      pressures: {
        'bgR': [..._ramp(0, 1990, 200, 120), ..._ramp(2000, 3000, 120, 120)],
      },
      gasSwitches: [_sw(id: 'gR', t: 2000, tankId: 'bgT', computerId: ratio)],
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a computer that started on a cylinder counts even where nothing says '
      'it shares it', () {
    // The Ratio logged only its switch to its own stage, so it names the
    // shared back gas nowhere, but it can have started on nothing else. The
    // Teric logged only its starting gas, or nothing: neither says the back
    // gas was left at 1604 s, before it lost its 50 bar.
    for (final tericSwitches in [
      [_sw(id: 'gT', t: 0, tankId: 'bg', computerId: teric)],
      const <GasSwitch>[],
    ]) {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            _tank(id: 'bg', order: 0, computerId: teric),
            _tank(
              id: 'stR',
              order: 1,
              role: TankRole.stage,
              o2: 50,
              computerId: ratio,
            ),
          ],
        ),
        pressures: {
          'bg': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
        },
        gasSwitches: [
          ...tericSwitches,
          _sw(id: 'gR', t: 1604, tankId: 'stR', computerId: ratio),
        ],
      );
      expect(det.detect(ctx).map((f) => f.params['tankId']), ['bg']);
    }
  });

  test('a computer that began recording late still declares its starting '
      'gas', () {
    // The Ratio woke at 90 s and logged the right side it was on, and nothing
    // after. That is where it started, not a switch, so it does not vouch for
    // the 50 bar the right side loses once the Teric is on its stage.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(
            id: 'left',
            order: 0,
            role: TankRole.sidemountLeft,
            computerId: teric,
            sharedComputerIds: const [ratio],
          ),
          _tank(
            id: 'right',
            order: 1,
            role: TankRole.sidemountRight,
            computerId: teric,
            sharedComputerIds: const [ratio],
          ),
          _tank(
            id: 'stT',
            order: 2,
            role: TankRole.stage,
            o2: 50,
            computerId: teric,
          ),
        ],
      ),
      sources: [
        _source(id: 'sT', computerId: teric, isPrimary: true),
        _source(id: 'sR', computerId: ratio),
      ],
      samples: const [QualitySample(t: 0, depth: 0)],
      sourceSamples: const {
        'sR': [QualitySample(t: 90, depth: 3)],
      },
      pressures: {
        'right': [..._ramp(0, 1600, 200, 200), ..._ramp(1610, 3000, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 90, tankId: 'right', computerId: ratio),
        _sw(id: 'gT', t: 1604, tankId: 'stT', computerId: teric),
      ],
    );
    expect(det.detect(ctx).single.params['tankId'], 'right');
  });

  test('a switch the diver adds on a one-computer dive does not hide an idle '
      'drop', () {
    // The back gas loses 50 bar while the Teric is on the stage. The switch
    // added at 2500 s belongs on the Teric's timeline: read alone, it would
    // put the diver on the back gas until then.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'bg', order: 0),
          _tank(id: 'st', order: 1, role: TankRole.stage, o2: 50),
        ],
      ),
      sources: [_source(id: 'sT', computerId: teric, isPrimary: true)],
      pressures: {
        'bg': [..._ramp(0, 1000, 200, 200), ..._ramp(1010, 1500, 200, 150)],
      },
      gasSwitches: [
        _sw(id: 'g1', t: 1000, tankId: 'st', computerId: teric),
        _sw(id: 'g2', t: 1500, tankId: 'bg', computerId: teric),
        _sw(id: 'gM', t: 2500, tankId: 'st'),
      ],
    );
    expect(det.detect(ctx).single.params['tankId'], 'bg');
  });

  group('a switch the diver adds on a merged dive does not hide an idle '
      'drop', () {
    // The back gas loses 50 bar while the Teric is on the stage. The switch
    // added at 2500 s belongs with the Teric's: on another timeline it would
    // put the diver on the back gas until then.
    final onStage = [
      _sw(id: 'g1', t: 1000, tankId: 'st', computerId: teric),
      _sw(id: 'g2', t: 1500, tankId: 'bg', computerId: teric),
    ];
    void expectBackGasFlagged({
      required List<GasSwitch> logged,
      String? owner = teric,
      List<String>? shared,
      List<DiveDataSource>? sources,
    }) {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            _tank(
              id: 'bg',
              order: 0,
              computerId: owner,
              sharedComputerIds: shared,
            ),
            _tank(
              id: 'st',
              order: 1,
              role: TankRole.stage,
              o2: 50,
              computerId: owner,
              sharedComputerIds: shared,
            ),
          ],
        ),
        sources:
            sources ??
            [
              _source(id: 'sT', computerId: teric, isPrimary: true),
              _source(id: 'sR', computerId: ratio),
            ],
        pressures: {
          'bg': [..._ramp(0, 1000, 200, 200), ..._ramp(1010, 1500, 200, 150)],
        },
        gasSwitches: [
          ...logged,
          _sw(id: 'gM', t: 2500, tankId: 'st'),
        ],
      );
      expect(det.detect(ctx).map((f) => f.params['tankId']), ['bg']);
    }

    test('where the other computer logged nothing', () {
      expectBackGasFlagged(logged: onStage, shared: const [ratio]);
    });

    test('where the cylinder\'s own computer logged nothing', () {
      expectBackGasFlagged(
        logged: onStage,
        owner: ratio,
        shared: const [teric],
      );
    });

    test('where the sharing list names a computer entry merged away', () {
      expectBackGasFlagged(logged: onStage, shared: const ['merged-away']);
    });

    test('where the other computer logged only its starting gas', () {
      expectBackGasFlagged(
        logged: [
          _sw(id: 'gR', t: 0, tankId: 'bg', computerId: ratio),
          ...onStage,
        ],
        shared: const [ratio],
      );
    });

    test('where the download was merged into a file import', () {
      expectBackGasFlagged(
        logged: onStage,
        owner: null,
        sources: [
          _source(id: 'import', isPrimary: true),
          _source(id: 'download', computerId: teric),
        ],
      );
    });
  });

  test('a sidemount dive does not start on a deco cylinder listed first', () {
    // Only the Ratio logged its starting gas and it never switched, so the
    // Teric's start is a guess: the left side, not the first cylinder.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(
            id: 'deco',
            order: 0,
            role: TankRole.deco,
            o2: 50,
            computerId: teric,
            sharedComputerIds: const [ratio],
          ),
          _tank(
            id: 'left',
            order: 1,
            role: TankRole.sidemountLeft,
            computerId: teric,
            sharedComputerIds: const [ratio],
          ),
          _tank(
            id: 'st',
            order: 2,
            role: TankRole.stage,
            o2: 32,
            computerId: teric,
          ),
        ],
      ),
      pressures: {
        'left': [..._ramp(0, 1600, 200, 120), ..._ramp(1610, 3000, 120, 120)],
      },
      gasSwitches: [
        _sw(id: 'gR', t: 0, tankId: 'left', computerId: ratio),
        _sw(id: 'g1', t: 1604, tankId: 'deco', computerId: teric),
        _sw(id: 'g2', t: 2000, tankId: 'st', computerId: teric),
      ],
    );
    expect(det.detect(ctx), isEmpty);
  });

  group('a computer says which gas was in use only while it recorded', () {
    // The Teric is the primary. Both computers share both cylinders.
    List<Object?> flagged({
      required (int, int) tericRecorded,
      required (int, int) ratioRecorded,
      required Map<String, List<QualityPressureSample>> pressures,
      required List<GasSwitch> gasSwitches,
    }) {
      List<QualitySample> span((int, int) recorded) => [
        QualitySample(t: recorded.$1, depth: 10),
        QualitySample(t: recorded.$2, depth: 10),
      ];
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            _tank(
              id: 'bg',
              order: 0,
              computerId: teric,
              sharedComputerIds: const [ratio],
            ),
            _tank(
              id: 'st',
              order: 1,
              role: TankRole.stage,
              o2: 50,
              computerId: teric,
              sharedComputerIds: const [ratio],
            ),
          ],
        ),
        sources: [
          _source(id: 'sT', computerId: teric, isPrimary: true),
          _source(id: 'sR', computerId: ratio),
        ],
        samples: span(tericRecorded),
        sourceSamples: {'sR': span(ratioRecorded)},
        pressures: pressures,
        gasSwitches: gasSwitches,
      );
      return [for (final f in det.detect(ctx)) f.params['tankId']];
    }

    test('one that started late does not vouch for the time before', () {
      expect(
        flagged(
          tericRecorded: (0, 3000),
          ratioRecorded: (500, 3000),
          pressures: {
            'bg': [..._ramp(0, 200, 200, 200), ..._ramp(210, 490, 200, 150)],
          },
          gasSwitches: [
            _sw(id: 'gT', t: 100, tankId: 'st', computerId: teric),
            _sw(id: 'gR1', t: 500, tankId: 'bg', computerId: ratio),
            _sw(id: 'gR2', t: 800, tankId: 'st', computerId: ratio),
          ],
        ),
        ['bg'],
      );
    });

    test('one that stopped early does not vouch for the time after', () {
      expect(
        flagged(
          tericRecorded: (0, 3000),
          ratioRecorded: (0, 1000),
          pressures: {
            'bg': [..._ramp(0, 1300, 200, 200), ..._ramp(1310, 1800, 200, 150)],
          },
          gasSwitches: [
            _sw(id: 'gT1', t: 300, tankId: 'st', computerId: teric),
            _sw(id: 'gR1', t: 305, tankId: 'st', computerId: ratio),
            _sw(id: 'gT2', t: 600, tankId: 'bg', computerId: teric),
            _sw(id: 'gR2', t: 605, tankId: 'bg', computerId: ratio),
            _sw(id: 'gT3', t: 1200, tankId: 'st', computerId: teric),
          ],
        ),
        ['bg'],
      );
    });

    test('where none was recording, the last gas each logged still counts', () {
      expect(
        flagged(
          tericRecorded: (0, 1000),
          ratioRecorded: (0, 990),
          pressures: {
            'st': [..._ramp(0, 1000, 200, 200), ..._ramp(1010, 1100, 200, 150)],
          },
          gasSwitches: [
            _sw(id: 'gT', t: 500, tankId: 'st', computerId: teric),
            _sw(id: 'gR', t: 505, tankId: 'st', computerId: ratio),
          ],
        ),
        isEmpty,
      );
    });
  });
}
