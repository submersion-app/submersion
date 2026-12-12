import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/gas_mod_detector.dart';
import 'package:submersion/features/data_quality/domain/detectors/source_conflict_detector.dart';
import 'package:submersion/features/data_quality/domain/detectors/tank_assignment_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank tank({
  String id = 't1',
  double o2 = 21.0,
  double he = 0,
  int order = 0,
  double? volume = 12,
  String? transmitterSerial,
  TankRole role = TankRole.backGas,
}) => domain.DiveTank(
  id: id,
  volume: volume,
  gasMix: domain.GasMix(o2: o2, he: he),
  order: order,
  transmitterSerial: transmitterSerial,
  role: role,
);

GasSwitch sw({
  required String id,
  required int t,
  required String tankId,
  double? depth,
}) => GasSwitch(
  id: id,
  diveId: 'd1',
  timestamp: t,
  tankId: tankId,
  depth: depth,
  createdAt: DateTime.utc(2026, 7, 1),
);

void main() {
  final entry = DateTime.utc(2026, 7, 1, 10);

  group('GasModDetector', () {
    const det = GasModDetector();

    test('EAN50 held at 35 m sustains ppO2 2.25 -> critical', () {
      // ppO2 = 0.50 * (35/10 + 1) = 0.50 * 4.5 = 2.25 >= 1.8.
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 50)]),
        samples: flatProfile(depth: 35),
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.severity, QualitySeverity.critical);
      expect(out.single.params['peakPpO2'], closeTo(2.25, 1e-9));
    });

    // Issue #4714: EAN32 stored 100 times too high read as ppO2 128 at 30 m,
    // a critical finding on every such dive. The impossible gas mix finding
    // names the mix; the time it is breathed is not judged until it is put
    // right.
    test('an impossible breathing mix leaves the dive to its own finding', () {
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 3200)]),
        samples: flatProfile(depth: 30),
      );
      expect(det.detect(ctx), isEmpty);
      // v5 is the bump that retires the findings such a mix produced.
      expect(det.version, greaterThanOrEqualTo(5));
    });

    test('a fine back gas is still judged beside an impossible stage', () {
      // 150% O2 is no mix dividing explains, so it stays until the diver
      // corrects it; the EAN50 breathed at 35 m is still too rich.
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(o2: 50),
            tank(id: 'stage', o2: 150, order: 1),
          ],
        ),
        samples: flatProfile(depth: 35),
      );
      final out = det.detect(ctx);
      expect(out.single.params['peakPpO2'], closeTo(2.25, 1e-9));
    });

    test('a fine gas switched to from an impossible one is judged', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(o2: 3200),
            tank(id: 'ean50', o2: 50, order: 1),
          ],
        ),
        samples: flatProfile(depth: 35),
        gasSwitches: [sw(id: 's1', t: 1200, tankId: 'ean50', depth: 35)],
      );
      final out = det.detect(ctx);
      // The ppO2 run on EAN50 from 1200 s; the switch itself is beyond its
      // MOD too. Nothing is said about the 3200% before the switch.
      expect(out.map((f) => f.params['o2Percent']), everyElement(50.0));
      expect(out.any((f) => f.params.containsKey('peakPpO2')), isTrue);
      expect(out.any((f) => f.params.containsKey('switchDepth')), isTrue);
    });

    test('a switch onto an impossible mix is not judged', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(),
            tank(id: 'stage', o2: 5000, order: 1),
          ],
        ),
        samples: flatProfile(depth: 30),
        gasSwitches: [sw(id: 's1', t: 1200, tankId: 'stage', depth: 30)],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('an impossible mix on a suit inflation bottle does not count', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(o2: 50),
            const domain.DiveTank(
              id: 'argon',
              order: 1,
              role: TankRole.suitInflation,
              gasMix: domain.GasMix(o2: 2100),
            ),
          ],
        ),
        samples: flatProfile(depth: 35),
      );
      expect(det.detect(ctx), hasLength(1));
    });

    // Issue #5607: the starting gas is the back gas by role, not whichever
    // cylinder sorts first. A deco bottle listed first (or tied on order)
    // must not put the whole bottom on EAN50.
    test('a deco cylinder sorted first is not the starting gas', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'ean50', o2: 50, role: TankRole.deco),
            tank(id: 'twin', o2: 21, order: 1, role: TankRole.twinSet),
          ],
        ),
        samples: flatProfile(depth: 38),
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a deco cylinder tied on order is not the starting gas', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'ean50', o2: 50, role: TankRole.deco),
            tank(id: 'o2', o2: 100, role: TankRole.deco),
            tank(id: 'twin', o2: 21, role: TankRole.twinSet),
          ],
        ),
        samples: flatProfile(depth: 38),
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a switch at the first sample still sets the starting gas', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'twin', o2: 21, role: TankRole.twinSet),
            tank(id: 'ean50', o2: 50, order: 1, role: TankRole.deco),
          ],
        ),
        samples: flatProfile(depth: 35),
        gasSwitches: [sw(id: 's0', t: 0, tankId: 'ean50')],
      );
      final out = det.detect(ctx);
      expect(out.single.params['o2Percent'], 50.0);
    });

    test('air at 30 m is clean (ppO2 0.84)', () {
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 21)]),
        samples: flatProfile(depth: 30),
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('switch to EAN50 recorded at 30 m exceeds its 22 m MOD', () {
      // MOD(1.6, 0.50) = (1.6/0.5 - 1) * 10 = 22 m; 30 > 22 + 1.
      final tanks = [
        tank(id: 'back', o2: 21),
        tank(id: 'deco', o2: 50, order: 1),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: tanks),
        samples: flatProfile(depth: 20), // shallow profile: no ppO2 run
        gasSwitches: [sw(id: 'gs1', t: 1200, tankId: 'deco', depth: 30)],
      );
      final out = det.detect(ctx);
      final modFinding = out.singleWhere(
        (f) => f.params.containsKey('modMeters'),
      );
      expect(modFinding.params['modMeters'], closeTo(22.0, 1e-9));
      expect(modFinding.params['switchDepth'], 30);
    });

    test('CCR dives are skipped entirely', () {
      final dive = makeTestDive(tanks: [tank(o2: 50)]);
      final ccrDive = dive.copyWith(diveMode: DiveMode.ccr);
      final ctx = makeContext(dive: ccrDive, samples: flatProfile(depth: 35));
      expect(det.detect(ctx), isEmpty);
    });

    test('OC dive with no tanks yields nothing', () {
      final ctx = makeContext(
        dive: makeTestDive(tanks: const []),
        samples: flatProfile(depth: 35),
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('EAN50 held at 24 m sustains ppO2 1.7 -> warning', () {
      // ppO2 = 0.50 * (24/10 + 1) = 1.7: above warn (1.6), below critical (1.8).
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 50)]),
        samples: flatProfile(depth: 24),
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.severity, QualitySeverity.warning);
      expect(out.single.params['peakPpO2'], closeTo(1.7, 1e-9));
    });

    test('honours a lowered diver ppO2 ceiling for the sustained run', () {
      // EAN32 at 35 m: ppO2 = 0.32 * 4.5 = 1.44. Clean on the default 1.6
      // ceiling, a warning for a diver who set their max to 1.4.
      final dive = makeTestDive(tanks: [tank(o2: 32)]);
      final samples = flatProfile(depth: 35);
      expect(det.detect(makeContext(dive: dive, samples: samples)), isEmpty);

      final out = det.detect(
        makeContext(dive: dive, samples: samples, ppO2MaxBar: 1.4),
      );
      expect(out, hasLength(1));
      expect(out.single.severity, QualitySeverity.warning);
      expect(out.single.params['peakPpO2'], closeTo(1.44, 1e-9));
    });

    test('honours a lowered diver ppO2 ceiling for the switch MOD', () {
      // MOD(1.4, 0.50) = 18 m; a switch at 22 m is past it only once the
      // diver's ceiling drops from the default 1.6 (MOD 22 m) to 1.4.
      final tanks = [
        tank(id: 'back', o2: 21),
        tank(id: 'deco', o2: 50, order: 1),
      ];
      final dive = makeTestDive(tanks: tanks);
      final switches = [sw(id: 'gs1', t: 1200, tankId: 'deco', depth: 22)];

      expect(
        det.detect(
          makeContext(
            dive: dive,
            samples: flatProfile(depth: 18),
            gasSwitches: switches,
          ),
        ),
        isEmpty,
      );

      final out = det.detect(
        makeContext(
          dive: dive,
          samples: flatProfile(depth: 18),
          gasSwitches: switches,
          ppO2MaxBar: 1.4,
        ),
      );
      final modFinding = out.singleWhere(
        (f) => f.params.containsKey('modMeters'),
      );
      expect(modFinding.params['modMeters'], closeTo(18.0, 1e-9));
    });

    test('a brief ppO2 excursion under the sustain window is not flagged', () {
      // One 1.7-bar sample, then shallow: the run is 0 s < ppO2SustainSeconds.
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 50)]),
        samples: const [
          QualitySample(t: 0, depth: 24),
          QualitySample(t: 10, depth: 5),
          QualitySample(t: 20, depth: 5),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('hypoxic 10/90 breathed at the surface is flagged', () {
      // fo2 0.10 < hypoxicFo2, depth < 3 m sustained for the whole profile.
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(o2: 10)]),
        samples: flatProfile(depth: 2),
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['o2Percent'], closeTo(10.0, 1e-9));
    });

    // The message names the mix, and a trimix stripped of its helium would
    // read as a different gas (issue #4209).
    test('hypoxic and ppO2 findings record the helium of the mix', () {
      final hypoxic = det.detect(
        makeContext(
          dive: makeTestDive(tanks: [tank(o2: 10, he: 70)]),
          samples: flatProfile(depth: 2),
        ),
      );
      expect(hypoxic.single.params['hePercent'], closeTo(70.0, 1e-9));

      final ppo2 = det.detect(
        makeContext(
          dive: makeTestDive(tanks: [tank(o2: 50, he: 20)]),
          samples: flatProfile(depth: 35),
        ),
      );
      expect(ppo2.single.params['hePercent'], closeTo(20.0, 1e-9));
    });

    test('switch-MOD guards skip null depth, unknown tank and zero-O2', () {
      final tanks = [
        tank(id: 'back', o2: 21),
        tank(id: 'zero', o2: 0, order: 1),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: tanks),
        samples: const [], // no ppO2/hypoxic runs
        gasSwitches: [
          sw(id: 'g-nodepth', t: 600, tankId: 'back', depth: null),
          sw(id: 'g-unknown', t: 700, tankId: 'ghost', depth: 30),
          sw(id: 'g-zero', t: 800, tankId: 'zero', depth: 30),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });
  });

  group('TankAssignmentDetector', () {
    const det = TankAssignmentDetector();

    test('drop concentrated while tank inactive is flagged', () {
      // Switch to deco at t=1200. Back tank drops 30 bar AFTER 1200 (100%
      // inactive drop > 70%, total 30 > 20).
      final tanks = [tank(id: 'back'), tank(id: 'deco', o2: 50, order: 1)];
      final backSeries = [
        const QualityPressureSample(t: 0, bar: 200),
        const QualityPressureSample(t: 1200, bar: 200),
        const QualityPressureSample(t: 1800, bar: 185),
        const QualityPressureSample(t: 2400, bar: 170),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: tanks),
        pressures: {'back': backSeries},
        gasSwitches: [sw(id: 'gs1', t: 1200, tankId: 'deco')],
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['tankId'], 'back');
      expect(out.single.params['inactiveDropBar'], closeTo(30, 1e-9));
    });

    test('twin series on two tanks flags a double-assigned transmitter', () {
      final series = [
        for (var t = 0; t <= 1200; t += 60)
          QualityPressureSample(t: t, bar: 200 - t * 0.05),
      ];
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a'),
            tank(id: 'b', order: 1),
          ],
        ),
        pressures: {'a': series, 'b': series},
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['meanDiffBar'], 0.0);
    });

    test('two tanks on the same transmitter serial are twins, no series '
        'needed', () {
      // Two computers paired to one transmitter, consolidated before the
      // serial gate existed: the same cylinder sits on the dive twice. The
      // serial alone is proof, whatever the pressure series look like.
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a', o2: 31, transmitterSerial: '180777'),
            tank(id: 'b', o2: 32, order: 1, transmitterSerial: '180777'),
          ],
        ),
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['tankIdA'], 'a');
      expect(out.single.params['tankIdB'], 'b');
      expect(out.single.params['sameTransmitter'], isTrue);
    });

    test('tanks on different transmitter serials are never twins, even with '
        'identical series', () {
      // Twin cylinders on the same mix each carry their own transmitter;
      // matching curves are a coincidence, not a double assignment.
      final series = [
        for (var t = 0; t <= 1200; t += 60)
          QualityPressureSample(t: t, bar: 200 - t * 0.05),
      ];
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a', transmitterSerial: '180777'),
            tank(id: 'b', order: 1, transmitterSerial: '180778'),
          ],
        ),
        pressures: {'a': series, 'b': series},
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('twin series logged on offset cadences are still matched', () {
      // Two computers at 10 s cadence, consolidated with a 3 s offset: no
      // two samples share a timestamp, but the curves are the same. Nearest
      // samples within the gap tolerance must be compared.
      final a = [
        for (var t = 0; t <= 1200; t += 10)
          QualityPressureSample(t: t, bar: 200 - t * 0.05),
      ];
      final b = [
        for (var t = 3; t <= 1200; t += 10)
          QualityPressureSample(t: t, bar: 200 - t * 0.05),
      ];
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a'),
            tank(id: 'b', order: 1),
          ],
        ),
        pressures: {'a': a, 'b': b},
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['meanDiffBar'], lessThan(1.0));
    });

    test('a zero sentinel serial on two tanks is not a shared transmitter', () {
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a', transmitterSerial: '0'),
            tank(id: 'b', order: 1, transmitterSerial: ' 0 '),
          ],
        ),
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('twin series are matched even when a series arrives out of order', () {
      // Sorting is skipped for already-ordered input; this pins that an
      // unordered series is still put in time order before the walk.
      final a = [
        for (var t = 0; t <= 1200; t += 60)
          QualityPressureSample(t: t, bar: 200 - t * 0.05),
      ];
      final b = a.reversed.toList();
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            tank(id: 'a'),
            tank(id: 'b', order: 1),
          ],
        ),
        pressures: {'a': a, 'b': b},
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.params['meanDiffBar'], 0.0);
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
        expect(
          det.detect(ctx).single.params.containsKey('keepTankId'),
          isFalse,
        );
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

    test('single-tank dives are skipped', () {
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank()]),
        pressures: {
          't1': [
            const QualityPressureSample(t: 0, bar: 200),
            const QualityPressureSample(t: 2400, bar: 60),
          ],
        },
      );
      expect(det.detect(ctx), isEmpty);
    });
  });

  group('SourceConflictDetector', () {
    const det = SourceConflictDetector();

    DiveDataSource source({
      required String id,
      bool primary = false,
      double? maxDepth,
      int? duration,
      double? waterTemp,
    }) => DiveDataSource(
      id: id,
      diveId: 'd1',
      isPrimary: primary,
      maxDepth: maxDepth,
      duration: duration,
      waterTemp: waterTemp,
      importedAt: entry,
      createdAt: entry,
    );

    test('two sources 40 vs 41 m agree within tolerance', () {
      // tol = max(2, 40 * 0.05) = 2; diff 1 <= 2.
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'p', primary: true, maxDepth: 40),
          source(id: 's', maxDepth: 41),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('30 vs 36 m conflict flags a warning with no salinity hint', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'p', primary: true, maxDepth: 30),
          source(id: 's', maxDepth: 36),
        ],
      );
      final out = det.detect(ctx);
      expect(out, hasLength(1));
      expect(out.single.severity, QualitySeverity.warning);
      expect(out.single.params['salinitySettingSuspected'], false);
      expect(out.single.params['depthRatio'], closeTo(1.2, 1e-9));
    });

    test('duration and temperature disagreements are info findings', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'p', primary: true, duration: 2400, waterTemp: 20),
          source(id: 's', duration: 3000, waterTemp: 26),
        ],
      );
      final out = det.detect(ctx);
      expect(out, hasLength(2));
      expect(out.map((f) => f.severity).toSet(), {QualitySeverity.info});
    });

    test('a short surface fragment listed first is not the reference', () {
      // A computer logged a 13 s, 1.7 m blip before the real descent, and no
      // source is marked primary. The two real recordings agree.
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'blip', maxDepth: 1.6764, duration: 13),
          source(id: 'black', maxDepth: 20.08632, duration: 2094),
          source(id: 'bronze', maxDepth: 19.9644, duration: 2067),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('with no primary, the longest recording is the reference', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'short', maxDepth: 12, duration: 900),
          source(id: 'long', maxDepth: 30, duration: 2400),
        ],
      );
      final out = det.detect(ctx);
      final depth = out.singleWhere(
        (f) => f.severity == QualitySeverity.warning,
      );
      expect(depth.params['sourceId'], 'short');
      expect(depth.params['primaryMaxDepth'], 30);
      final duration = out.singleWhere(
        (f) => f.severity == QualitySeverity.info,
      );
      expect(duration.params['primarySeconds'], 2400);
    });

    test('with no primary, equal lengths fall to the deeper recording', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'shallow', maxDepth: 10, duration: 2400),
          source(id: 'deep', maxDepth: 30, duration: 2400),
        ],
      );
      final out = det.detect(ctx);
      expect(out.single.params['sourceId'], 'shallow');
      expect(out.single.params['primaryMaxDepth'], 30);
    });

    test('a primary that is only a fragment gives way to a real recording', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'blip', primary: true, maxDepth: 1.7, duration: 13),
          source(id: 'a', maxDepth: 20, duration: 2094),
          source(id: 'b', maxDepth: 20.1, duration: 2067),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a recording of unknown length is still compared', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'p', primary: true, maxDepth: 30, duration: 2400),
          source(id: 's', maxDepth: 36),
        ],
      );
      expect(det.detect(ctx), hasLength(1));
    });

    // Issue #5610: recordings that cover only part of the primary's window.
    group('partial recordings', () {
      // A recording of its own, which shows the source was partial.
      const ownTrace = [QualitySample(t: 0, depth: 5)];

      DiveDataSource timed({
        required String id,
        required int startOffset,
        int? duration,
        int? exitOffset,
        bool primary = false,
        double? maxDepth,
        double? waterTemp,
        String? sourceFormat,
      }) => DiveDataSource(
        id: id,
        diveId: 'd1',
        isPrimary: primary,
        sourceFormat: sourceFormat,
        maxDepth: maxDepth,
        duration: duration,
        waterTemp: waterTemp,
        entryTime: entry.add(Duration(seconds: startOffset)),
        exitTime: exitOffset == null
            ? null
            : entry.add(Duration(seconds: exitOffset)),
        importedAt: entry,
        createdAt: entry,
      );

      test('a recording of unknown length but known times is a fragment', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 3000,
              maxDepth: 34,
              waterTemp: 7,
            ),
            timed(
              id: 's',
              startOffset: 600,
              exitOffset: 626,
              maxDepth: 1.8,
              waterTemp: 14,
            ),
          ],
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('a computer log inside a longer logbook runtime is no conflict', () {
        // The logbook counts a pre-dip, the pause and the main dive; the
        // computer recorded only the main dive.
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'log',
              primary: true,
              startOffset: 0,
              duration: 3134,
              maxDepth: 28.8,
            ),
            timed(id: 'dc', startOffset: 1620, duration: 1501, maxDepth: 28.8),
          ],
          sourceSamples: {'dc': ownTrace},
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('a downloaded dip inside a long logbook runtime is no conflict '
          'even without linked samples', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(id: 'log', primary: true, startOffset: 0, duration: 10830),
            timed(
              id: 'dc',
              startOffset: 1598,
              duration: 118,
              sourceFormat: 'dive_computer',
            ),
          ],
        );
        expect(det.detect(ctx), isEmpty);
      });

      // Issue #4574: an old UDDF export wrote the bottom time as the dive
      // time. Such a source starts with the primary but has no recording of
      // its own to show it was partial, so its length is still judged.
      test('a source without its own samples is still compared on '
          'duration', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(id: 'p', primary: true, startOffset: 0, duration: 2880),
            timed(id: 'file', startOffset: 0, duration: 480),
          ],
        );
        final out = det.detect(ctx);
        expect(out.single.params['sourceSeconds'], 480);
      });

      test('the window depth is read only from the primary\'s own trace', () {
        // No source is marked primary: the reference is the longest source,
        // whose times need not match the samples the context holds.
        final ctx = makeContext(
          dive: makeTestDive(),
          samples: flatProfile(depth: 10, durationSeconds: 3000),
          sources: [
            timed(id: 'a', startOffset: 0, duration: 3000, maxDepth: 30),
            timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 29),
          ],
          sourceSamples: {'b': ownTrace},
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('a shallow part of a session without a primary is no depth '
          'conflict', () {
        // The longest source reaches 30 m; a second computer recorded only
        // a shallow part of the session. With no primary, nothing tells the
        // reference's depth within that part.
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(id: 'a', startOffset: 0, duration: 3000, maxDepth: 30),
            timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 8),
          ],
          sourceSamples: {'b': ownTrace},
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('a short dip is compared with the primary depth in its window', () {
        final samples = [
          for (var t = 0; t <= 3000; t += 10)
            QualitySample(
              t: t,
              depth: t < 1800 ? 30 : (t >= 2030 && t <= 2130 ? 3.3 : 1),
            ),
        ];
        final ctx = makeContext(
          dive: makeTestDive(),
          samples: samples,
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 3000,
              maxDepth: 30,
            ),
            timed(id: 's', startOffset: 2030, duration: 100, maxDepth: 3.4),
          ],
          sourceSamples: {'s': ownTrace},
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('a partial recording deeper than the primary in its window is '
          'still a conflict', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          samples: flatProfile(depth: 10, durationSeconds: 3000),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 3000,
              maxDepth: 10,
            ),
            timed(id: 's', startOffset: 600, duration: 1200, maxDepth: 25),
          ],
          sourceSamples: {'s': ownTrace},
        );
        final out = det.detect(ctx);
        expect(out.single.params['sourceMaxDepth'], 25);
        expect(out.single.params['primaryMaxDepth'], 10);
      });

      test('a longer recording is still compared on duration', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(id: 'p', primary: true, startOffset: 0, duration: 2400),
            timed(id: 's', startOffset: 0, duration: 3000),
          ],
        );
        expect(det.detect(ctx), hasLength(1));
      });

      test('identical copies of one recording raise one finding', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
            ),
            timed(id: 'copy1', startOffset: 0, duration: 2400, maxDepth: 24),
            timed(id: 'copy2', startOffset: 0, duration: 2400, maxDepth: 24),
          ],
        );
        expect(det.detect(ctx), hasLength(1));
      });

      test('two sources alike but for the water temperature are no copies', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
              waterTemp: 7,
            ),
            timed(
              id: 's',
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
              waterTemp: 14,
            ),
          ],
        );
        final out = det.detect(ctx);
        expect(out.single.params['sourceTempC'], 14);
      });

      test('a copy of a source that disagrees on temperature raises one '
          'finding', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
              waterTemp: 24,
            ),
            for (final id in ['b', 'c'])
              timed(
                id: id,
                startOffset: 0,
                duration: 2400,
                maxDepth: 30,
                waterTemp: 18,
              ),
          ],
        );
        expect(det.detect(ctx), hasLength(1));
      });

      test('a copy without a temperature is still a copy', () {
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
              waterTemp: 7,
            ),
            timed(id: 'copy', startOffset: 0, duration: 2400, maxDepth: 30),
          ],
        );
        expect(det.detect(ctx), isEmpty);
      });

      test('without a primary the reference is the longest by entry to '
          'exit too', () {
        // 'a' knows no duration but runs 50 min from entry to exit; 'b' is
        // a 20 min recording of a shallow part. 'a' is the reference, so
        // 'b' is a part of it, not a deeper dive 'a' fails to match.
        final ctx = makeContext(
          dive: makeTestDive(),
          sources: [
            timed(id: 'a', startOffset: 0, exitOffset: 3000, maxDepth: 30),
            timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 8),
          ],
          sourceSamples: {'b': ownTrace},
        );
        expect(det.detect(ctx), isEmpty);
      });
    });

    test('nothing is compared when every recording is a fragment', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          source(id: 'a', maxDepth: 1.7, duration: 13),
          source(id: 'b', maxDepth: 6, duration: 40),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });
  });
}
