import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/missing_gas_switch_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank tank({
  required String id,
  required int order,
  TankRole role = TankRole.backGas,
  double o2 = 21.0,
  double he = 0.0,
}) => domain.DiveTank(
  id: id,
  volume: 11,
  gasMix: domain.GasMix(o2: o2, he: he),
  order: order,
  role: role,
);

/// A reading every 10 s from 0 to [end], starting at [startBar] and falling
/// at [barPerMinute] wherever [falling] says the cylinder is being breathed.
List<QualityPressureSample> pressure({
  required int end,
  required double startBar,
  required bool Function(int t) falling,
  double barPerMinute = 2.0,
}) {
  final out = <QualityPressureSample>[];
  var bar = startBar;
  for (var t = 0; t <= end; t += 10) {
    if (t > 0 && falling(t)) bar -= barPerMinute * 10 / 60;
    out.add(QualityPressureSample(t: t, bar: bar));
  }
  return out;
}

/// A depth sample every 10 s from 0 to [end], the depth [depthAt] gives.
List<QualitySample> profile(int end, double Function(int t) depthAt) => [
  for (var t = 0; t <= end; t += 10) QualitySample(t: t, depth: depthAt(t)),
];

GasSwitch sw({required String id, required int t, required String tankId}) =>
    GasSwitch(
      id: id,
      diveId: 'd1',
      timestamp: t,
      tankId: tankId,
      createdAt: DateTime.utc(2026, 7, 1),
    );

/// Back gas breathed to 30:00 at 30 m, then EAN50 from 30:00 at 21 m.
DiveQualityContext decoDive({
  List<GasSwitch> gasSwitches = const [],
  double switchDepth = 21,
  DiveMode diveMode = DiveMode.oc,
  TankRole decoRole = TankRole.deco,
  List<QualitySample>? samples,
  bool switchesEdited = false,
  double decoO2 = 50,
}) => makeContext(
  dive: makeTestDive(
    diveMode: diveMode,
    tanks: [
      tank(id: 'back', order: 0),
      tank(id: 'deco', order: 1, o2: decoO2, role: decoRole),
    ],
  ).copyWith(gasSwitchesEdited: switchesEdited),
  samples: samples ?? profile(3000, (t) => t < 1800 ? 30 : switchDepth),
  pressures: {
    'back': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1800),
    'deco': pressure(end: 3000, startBar: 200, falling: (t) => t > 1800),
  },
  gasSwitches: gasSwitches,
);

QualityFinding? missingSwitchFinding(List<QualityFinding> findings) {
  expect(findings.length, lessThanOrEqualTo(1));
  return findings.firstOrNull;
}

/// Issue #165: a dive whose cylinder pressures show a switch the computer
/// never logged.
void main() {
  const det = MissingGasSwitchDetector();

  test('a deco bottle breathed with no switch logged is flagged', () {
    final finding = missingSwitchFinding(det.detect(decoDive()));

    expect(finding, isNotNull);
    expect(finding!.severity, QualitySeverity.warning);
    expect(finding.detectorId, 'missing_gas_switch');
    expect(finding.category, QualityCategory.tank);
    expect(finding.computerId, isNull);
    final switches = finding.params['missingSwitches'] as List;
    expect(switches, hasLength(1));
    final first = switches.single as Map;
    expect(first['tankId'], 'deco');
    expect(first['tankPosition'], 1);
    expect(first['t'] as int, closeTo(1800, 30));
    expect(first['depth'], 21);
    expect(first['o2Percent'], 50);
    expect(first['hePercent'], 0);
    expect(finding.params['deepStarts'], isEmpty);
  });

  // Issue #4714: a mix stored 100 times too high has a MOD of nothing, so
  // every start on it would read as too deep. The impossible gas mix
  // finding names it; this check waits for the mix to be put right.
  test('a dive with an impossible breathing mix is left alone', () {
    expect(det.detect(decoDive(decoO2: 5000)), isEmpty);
    // v4 is the bump that retires the findings such a mix produced.
    expect(det.version, greaterThanOrEqualTo(4));
  });

  test('a dive with a logged switch is left to the idle-tank check', () {
    final findings = det.detect(
      decoDive(
        gasSwitches: [sw(id: 'gs1', t: 1800, tankId: 'deco')],
      ),
    );
    expect(missingSwitchFinding(findings), isNull);
  });

  test('a switch list the diver emptied in the editor is left alone', () {
    // An empty list the diver owns is their call, not a missing switch.
    expect(
      missingSwitchFinding(det.detect(decoDive(switchesEdited: true))),
      isNull,
    );
  });

  test('a start deeper than the gas MOD is reported, never suggested', () {
    final finding = missingSwitchFinding(det.detect(decoDive(switchDepth: 40)));

    expect(finding, isNotNull);
    expect(finding!.params['missingSwitches'], isEmpty);
    final deep = (finding.params['deepStarts'] as List).single as Map;
    expect(deep['tankId'], 'deco');
    expect(deep['tankPosition'], 1);
    expect(deep['depth'], 40);
    expect(deep['modMeters'] as double, closeTo(22, 1));
  });

  test('a start within the MOD tolerance is still suggested', () {
    // EAN50's MOD at 1.6 bar is about 22 m; 22.5 m is inside the 1 m
    // allowance the switch-depth check grants.
    final finding = missingSwitchFinding(
      det.detect(decoDive(switchDepth: 22.5)),
    );
    expect(finding!.params['missingSwitches'], hasLength(1));
    expect(finding.params['deepStarts'], isEmpty);
  });

  test('rebreather dives are left to the loop and bailout checks', () {
    final findings = det.detect(decoDive(diveMode: DiveMode.ccr));
    expect(missingSwitchFinding(findings), isNull);
  });

  test('a loop cylinder draining is never a missed switch', () {
    final findings = det.detect(decoDive(decoRole: TankRole.diluent));
    expect(missingSwitchFinding(findings), isNull);
  });

  test('a dive without a depth profile is skipped', () {
    final findings = det.detect(decoDive(samples: const []));
    expect(missingSwitchFinding(findings), isNull);
  });

  test('a single-cylinder dive is skipped', () {
    final ctx = makeContext(
      dive: makeTestDive(tanks: [tank(id: 'back', order: 0)]),
      samples: profile(3000, (_) => 20),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t > 1200),
      },
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a later turn on the starting cylinder alone suggests nothing', () {
    // The first cylinder held, then fell: with nothing breathed before it,
    // the timeline already has it in use, so there is no switch to add.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 20),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t > 600),
        'deco': pressure(end: 3000, startBar: 200, falling: (_) => false),
      },
    );
    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  test('a sidemount rotation suggests every turn, back to the first too', () {
    bool onLeft(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
        ],
      ),
      samples: profile(2400, (_) => 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: onLeft),
        'right': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onLeft(t),
        ),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect([for (final s in switches) s['tankId']], ['right', 'left', 'right']);
    expect(switches[0]['t'] as int, closeTo(600, 30));
    expect(switches[1]['t'] as int, closeTo(1200, 30));
    expect(switches[2]['t'] as int, closeTo(1800, 30));
  });

  test('a dive begun on the second cylinder starts with a switch to it', () {
    // Issue #4335: the right cylinder falls from the first reading, so the
    // dive began on it, not on the left one the timeline defaults to.
    bool onRight(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
        ],
      ),
      samples: profile(2400, (t) => t == 0 ? 0 : 18),
      pressures: {
        'left': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onRight(t),
        ),
        'right': pressure(end: 2400, startBar: 200, falling: onRight),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect(
      [for (final s in switches) s['tankId']],
      ['right', 'left', 'right', 'left'],
    );
    expect(switches[0]['t'], 0);
    expect(switches[0]['depth'], 0);
    expect(switches[1]['t'] as int, closeTo(600, 30));
    expect(switches[2]['t'] as int, closeTo(1200, 30));
    expect(switches[3]['t'] as int, closeTo(1800, 30));
  });

  test('a lone transmitter held at the start puts the diver on the other', () {
    // One-sided sidemount with the transmitter on the left: it holds until
    // 10:00, so the dive began on the right cylinder.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
        ],
      ),
      samples: profile(2400, (t) => t == 0 ? 0 : 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: (t) => t > 600),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect([for (final s in switches) s['tankId']], ['right', 'left']);
    expect(switches[0]['t'], 0);
    expect(switches[1]['t'] as int, closeTo(600, 30));
  });

  // Issue #5611: a stage listed first with the back gas role, while the
  // pressures show the twinset was breathed from the start. The dive starts
  // on the twinset; no switch onto air in the middle of the dive.
  test('a leaner cylinder breathed from the start starts the dive', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'ean40', order: 0, o2: 40),
          tank(id: 'twin', order: 0, role: TankRole.twinSet),
        ],
      ),
      samples: profile(3000, (t) => t == 0 ? 0 : (t < 1400 ? 25 : 18)),
      pressures: {
        'twin': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1400),
        'ean40': pressure(end: 3000, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect([for (final s in switches) s['tankId']], ['twin', 'ean40']);
    expect(switches[0]['t'], 0);
    expect(switches[1]['t'] as int, closeTo(1400, 30));
  });

  test('switches between cylinders on one gas are info, not a warning', () {
    // Issue #5611: sidemount on two air cylinders. The switches are real,
    // but they change neither deco nor MOD.
    bool onLeft(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          // Within half a point of the left one's mix: the same gas.
          tank(id: 'right', order: 1, role: TankRole.sidemountRight, o2: 21.3),
        ],
      ),
      samples: profile(2400, (_) => 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: onLeft),
        'right': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onLeft(t),
        ),
      },
    );
    expect(
      missingSwitchFinding(det.detect(ctx))!.severity,
      QualitySeverity.info,
    );
    expect(
      missingSwitchFinding(det.detect(decoDive()))!.severity,
      QualitySeverity.warning,
    );
  });

  test('an unused stage of another gas keeps one-gas switches info', () {
    // Two air sidemount cylinders breathed in turn and an EAN50 stage
    // carried but never breathed: the switches change no gas.
    bool onLeft(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
          tank(id: 'stage', order: 2, role: TankRole.stage, o2: 50),
        ],
      ),
      samples: profile(2400, (_) => 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: onLeft),
        'right': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onLeft(t),
        ),
        'stage': pressure(end: 2400, startBar: 200, falling: (_) => false),
      },
    );
    final finding = missingSwitchFinding(det.detect(ctx))!;
    expect(
      {
        for (final s in finding.params['missingSwitches'] as List)
          (s as Map)['tankId'],
      },
      {'left', 'right'},
    );
    expect(finding.severity, QualitySeverity.info);
  });

  test('a switch is never placed at the surface between two descents', () {
    // Issue #5611: an entry that joins two descents. The second cylinder's
    // pressure starts falling during the surface interval, as the diver
    // breathes it before the second descent at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'second', order: 1, o2: 32),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(end: 3600, startBar: 200, falling: (t) => t <= 600),
        'second': pressure(end: 3600, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    final toSecond = switches.singleWhere((s) => s['tankId'] == 'second');
    expect(toSecond['t'] as int, greaterThanOrEqualTo(1600));
    expect(toSecond['depth'] as double, greaterThan(0.75));
  });

  test('of two regulators tried at the surface, the later one is taken '
      'down', () {
    // The diver tries the EAN32 regulator at 11:40, then the EAN28 one at
    // 23:20, and descends on that one at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'tried', order: 1, o2: 32),
          tank(id: 'taken', order: 2, o2: 28),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(end: 3600, startBar: 200, falling: (t) => t <= 600),
        'tried': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t > 700 && t <= 1400,
        ),
        'taken': pressure(end: 3600, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    final atDescent = switches.where((s) => (s['t'] as int) >= 1600).toList();
    expect(atDescent.first['tankId'], 'taken');
  });

  test('a regulator tried at the surface and put back asks for no switch', () {
    // The diver tries the EAN32 regulator at 11:40, goes back to the first
    // cylinder at 23:20 and descends on it at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'tried', order: 1, o2: 32),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t <= 600 || t > 1400,
        ),
        'tried': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t > 700 && t <= 1400,
        ),
      },
    );

    final switches = [
      for (final s
          in missingSwitchFinding(det.detect(ctx))?.params['missingSwitches']
                  as List? ??
              const [])
        s as Map,
    ];
    expect(switches.where((s) => (s['t'] as int) >= 1600), isEmpty);
  });

  test('a bottle falling from its first reading never starts the dive', () {
    // Back gas carries no transmitter; the EAN50's reading falls from the
    // start as it cools. It must not put the diver on EAN50 at the surface.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (t) => t < 1800 ? 30 : 21),
      pressures: {
        'deco': pressure(end: 3000, startBar: 200, falling: (t) => t <= 600),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in (finding?.params['missingSwitches'] as List?) ?? [])
        s as Map,
    ];
    expect(switches.where((s) => s['t'] == 0), isEmpty);
  });

  test('one-sided sidemount: every hand-over to the other cylinder', () {
    // Only the right cylinder carries a transmitter. It is breathed from
    // 10:00 to 20:00 and again from 30:00 to 40:00, so the diver was on the
    // left one from 20:00 to 30:00 and from 40:00 to the end.
    bool onRight(int t) => (t > 600 && t <= 1200) || (t > 1800 && t <= 2400);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
        ],
      ),
      samples: profile(3000, (_) => 18),
      pressures: {
        'right': pressure(end: 3000, startBar: 200, falling: onRight),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect(
      [for (final s in switches) s['tankId']],
      ['right', 'left', 'right', 'left'],
    );
    expect(switches[0]['t'] as int, closeTo(600, 30));
    expect(switches[1]['t'] as int, closeTo(1200, 30));
    expect(switches[2]['t'] as int, closeTo(1800, 30));
    expect(switches[3]['t'] as int, closeTo(2400, 30));
    expect(switches[1]['depth'], 18);
    expect(finding.params.containsKey('unplacedRestart'), isFalse);
  });

  test('a back gas transmitter alone shows the switch to the deco bottle', () {
    // The EAN50 carries no transmitter. The diver reaches 21 m at 29:00 and
    // switches at 30:00, where back gas stops falling and then holds.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (t) => t < 1740 ? 30 : 21),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1800),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final first = (finding!.params['missingSwitches'] as List).single as Map;
    expect(first['tankId'], 'deco');
    expect(first['t'] as int, closeTo(1800, 30));
    expect(first['depth'], 21);
  });

  test('a cylinder left at the surface hands over to nothing', () {
    // Back gas is breathed until the diver surfaces at 47:50; the
    // transmitter goes on logging the full cylinder at the surface.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (t) => t < 2870 ? 20 : 0),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t < 2870),
      },
    );

    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  // A 15 L back gas loses 3 bar a minute at 30 m, and only 1.2 at a 5 m
  // stop: too slow to read as falling, though the diver is still on it.
  List<QualityPressureSample> backGas(int end, bool Function(int t) deep) {
    final out = <QualityPressureSample>[];
    var bar = 200.0;
    for (var t = 0; t <= end; t += 10) {
      if (t > 0) bar -= (deep(t) ? 3.0 : 1.2) * 10 / 60;
      out.add(QualityPressureSample(t: t, bar: bar));
    }
    return out;
  }

  DiveQualityContext withPony({
    required List<QualitySample> samples,
    required List<QualityPressureSample> back,
  }) => makeContext(
    dive: makeTestDive(
      tanks: [
        tank(id: 'back', order: 0),
        tank(id: 'pony', order: 1, role: TankRole.pony),
      ],
    ),
    samples: samples,
    pressures: {'back': back},
  );

  test('a slow safety stop on back gas hands over to nothing', () {
    final ctx = withPony(
      samples: profile(2800, (t) => t < 2400 ? 30 : (t < 2760 ? 5 : 0)),
      back: backGas(2760, (t) => t <= 2400),
    );

    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  test('a slow shallow stretch on back gas is no restart', () {
    // 30 m, then 5 m from 20:00 to 30:00, then 30 m again until 45:00.
    bool deep(int t) => t <= 1200 || (t > 1800 && t <= 2700);
    final ctx = withPony(
      samples: profile(2800, (t) => t <= 2700 ? (deep(t) ? 30 : 5) : 0),
      back: backGas(2700, deep),
    );

    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  test('a transmitter that stops reporting hands over to nothing', () {
    // The back gas readings end mid-fall at 30:00; nothing shows it held.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 20),
      pressures: {
        'back': pressure(end: 1800, startBar: 200, falling: (_) => true),
      },
    );

    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  test('an inferred return deeper than its MOD is named only once', () {
    // Back gas breathed to 10:00, the EAN50 at 40 m from 10:00 to 20:00,
    // then back gas again. The EAN50's own start is the too-deep one; the
    // return inferred from the back gas restart lands on the same moment.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 40),
      pressures: {
        'back': pressure(
          end: 3000,
          startBar: 200,
          falling: (t) => t <= 600 || t > 1200,
        ),
        'deco': pressure(
          end: 3000,
          startBar: 200,
          falling: (t) => t > 600 && t <= 1200,
        ),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    expect(finding!.params['missingSwitches'], isEmpty);
    final deep = finding.params['deepStarts'] as List;
    expect(deep, hasLength(1));
    expect((deep.single as Map)['tankId'], 'deco');
  });

  test('a restart with more than two cylinders offers no switch', () {
    // Back gas and the O2 carry no transmitter, so when the EAN50 is
    // breathed again at 30:00 the pressures cannot say which one the diver
    // was on from 20:00.
    bool onDeco(int t) => (t > 600 && t <= 1200) || (t > 1800 && t <= 2400);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
          tank(id: 'o2', order: 2, o2: 100, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 6),
      pressures: {'deco': pressure(end: 3000, startBar: 200, falling: onDeco)},
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    expect(finding!.params['missingSwitches'], isEmpty);
    final restart = finding.params['unplacedRestart'] as Map;
    expect(restart['tankId'], 'deco');
    expect(restart['tankPosition'], 1);
    expect(restart['t'] as int, closeTo(1800, 30));
  });

  test('a restart on back gas stays a warning: the gas between is unknown', () {
    // Back gas is breathed again at 30:00 after a pause; one of the two
    // cylinders without a transmitter, the twin or the EAN50, was breathed
    // in between, and the pressures cannot say which.
    bool onBack(int t) => t <= 1200 || t > 1800;
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'twin', order: 1),
          tank(id: 'deco', order: 2, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 6),
      pressures: {'back': pressure(end: 3000, startBar: 200, falling: onBack)},
    );

    final finding = missingSwitchFinding(det.detect(ctx))!;
    expect((finding.params['unplacedRestart'] as Map)['tankId'], 'back');
    expect(finding.severity, QualitySeverity.warning);
  });

  test('a too-deep start after an unplaced restart is still named', () {
    // As above, then the O2 starts losing pressure at 20 m from 40:00.
    bool onDeco(int t) => (t > 600 && t <= 1200) || (t > 1800 && t <= 2400);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
          tank(id: 'o2', order: 2, o2: 100, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (t) => t < 2400 ? 6 : 20),
      pressures: {
        'deco': pressure(end: 3000, startBar: 200, falling: onDeco),
        'o2': pressure(end: 3000, startBar: 200, falling: (t) => t > 2400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    expect(finding!.params['missingSwitches'], isEmpty);
    expect((finding.params['unplacedRestart'] as Map)['tankId'], 'deco');
    final deep = (finding.params['deepStarts'] as List).single as Map;
    expect(deep['tankId'], 'o2');
    expect(deep['depth'], 20);
  });

  test('a dive starts on its back gas even when a bottle is listed first', () {
    // The EAN50 is cylinder 1; the gas timeline still starts on back gas.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'deco', order: 0, o2: 50, role: TankRole.deco),
          tank(id: 'back', order: 1),
        ],
      ),
      samples: profile(3000, (t) => t < 1800 ? 30 : 21),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1800),
        'deco': pressure(end: 3000, startBar: 200, falling: (t) => t > 1800),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final first = (finding!.params['missingSwitches'] as List).single as Map;
    expect(first['tankId'], 'deco');
    expect(first['tankPosition'], 0);
    expect(first['t'] as int, closeTo(1800, 30));
  });

  test('a start before the profile begins is not a switch', () {
    // The transmitters logged from 0:00, the profile only from 15:00; the
    // EAN50's start at 5:00 has no depth to judge it by.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'deco', order: 1, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: [
        for (var t = 900; t <= 3000; t += 10) QualitySample(t: t, depth: 20),
      ],
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t <= 300),
        'deco': pressure(end: 3000, startBar: 200, falling: (t) => t > 300),
      },
    );

    expect(missingSwitchFinding(det.detect(ctx)), isNull);
  });

  test('a start after the profile ends is not a switch', () {
    // The transmitter kept logging at the surface; the profile stopped at
    // 25:00, before the bottle's start at 30:00.
    final finding = missingSwitchFinding(
      det.detect(decoDive(samples: profile(1500, (_) => 21))),
    );
    expect(finding, isNull);
  });

  test('two cylinders starting on one second suggest the first in dive '
      'order', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'stage-b', order: 2, o2: 50, role: TankRole.stage),
          tank(id: 'stage-a', order: 1, o2: 50, role: TankRole.stage),
        ],
      ),
      samples: profile(3000, (_) => 20),
      pressures: {
        'back': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1800),
        'stage-b': pressure(end: 3000, startBar: 200, falling: (t) => t > 1800),
        'stage-a': pressure(end: 3000, startBar: 200, falling: (t) => t > 1800),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = finding!.params['missingSwitches'] as List;
    expect([for (final s in switches) (s as Map)['tankId']], ['stage-a']);
  });

  test('a start between profile samples gets the interpolated depth', () {
    // One sample a minute: 22 m at 30:00, 16 m at 31:00. The bottle starts
    // a few seconds after 30:00, so its depth lies between the two.
    final finding = missingSwitchFinding(
      det.detect(
        decoDive(
          samples: [
            for (var t = 0; t <= 3000; t += 60)
              QualitySample(t: t, depth: t <= 1800 ? 22 : 16),
          ],
        ),
      ),
    );
    final first = (finding!.params['missingSwitches'] as List).single as Map;
    final t = first['t'] as int;
    expect(t, greaterThan(1800));
    expect(t, lessThan(1860));
    expect(first['depth'] as double, closeTo(22 - 6 * (t - 1800) / 60, 1e-9));
  });
}
