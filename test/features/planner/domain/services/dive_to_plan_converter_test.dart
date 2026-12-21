import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/services/dive_to_plan_converter.dart';

DivePlanState _defaults() {
  final now = DateTime.now();
  return DivePlanState(
    id: 'template',
    name: 'template',
    segments: const [],
    tanks: [
      const DiveTank(
        id: 'default-tank',
        name: 'Primary',
        volume: 11.1,
        workingPressure: 207,
        startPressure: 200,
        gasMix: GasMix(o2: 21, he: 0),
        role: TankRole.backGas,
        order: 0,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

Dive _dive({
  required List<DiveProfilePoint> profile,
  List<DiveTank> tanks = const [],
  WaterType? waterType,
  double? altitude,
}) {
  return Dive(
    id: 'dive-1',
    dateTime: DateTime(2026, 1, 1, 9),
    profile: profile,
    tanks: tanks,
    waterType: waterType,
    altitude: altitude,
  );
}

List<DiveProfilePoint> _squareProfile({
  int descentSeconds = 120,
  int bottomSeconds = 1200,
  double depth = 30,
  int ascentSeconds = 300,
  int stepSeconds = 10,
}) {
  final points = <DiveProfilePoint>[];
  var t = 0;
  // Descent.
  for (; t <= descentSeconds; t += stepSeconds) {
    points.add(
      DiveProfilePoint(timestamp: t, depth: depth * t / descentSeconds),
    );
  }
  // Bottom.
  final bottomEnd = descentSeconds + bottomSeconds;
  for (; t <= bottomEnd; t += stepSeconds) {
    points.add(DiveProfilePoint(timestamp: t, depth: depth));
  }
  // Ascent to surface (with no explicit deco modelling here).
  final ascentEnd = bottomEnd + ascentSeconds;
  for (; t <= ascentEnd; t += stepSeconds) {
    final frac = (t - bottomEnd) / ascentSeconds;
    points.add(DiveProfilePoint(timestamp: t, depth: depth * (1 - frac)));
  }
  return points;
}

List<DiveProfilePoint> _multilevelProfile() {
  final points = <DiveProfilePoint>[];
  var t = 0;
  void ramp(int seconds, double fromDepth, double toDepth, int step) {
    for (var s = 0; s <= seconds; s += step) {
      final frac = s / seconds;
      points.add(
        DiveProfilePoint(
          timestamp: t + s,
          depth: fromDepth + (toDepth - fromDepth) * frac,
        ),
      );
    }
    t += seconds;
  }

  ramp(120, 0, 40, 10); // descent to 40m
  ramp(600, 40, 40, 10); // level 1: 10 min at 40m
  ramp(60, 40, 25, 10); // up to 25m
  ramp(600, 25, 25, 10); // level 2: 10 min at 25m
  ramp(60, 25, 12, 10); // up to 12m
  ramp(900, 12, 12, 10); // level 3: 15 min at 12m
  ramp(300, 12, 0, 10); // ascent
  return points;
}

List<DiveProfilePoint> _sawToothProfile() {
  final base = _squareProfile(bottomSeconds: 900);
  return [
    for (final p in base)
      DiveProfilePoint(
        timestamp: p.timestamp,
        depth: p.depth + (p.timestamp % 20 == 0 ? 0.3 : -0.3),
      ),
  ];
}

void main() {
  const converter = DiveToPlanConverter();

  group('DiveToPlanConverter', () {
    DivePlanState run(
      List<DiveProfilePoint> profile,
      int levels, {
      List<DiveTank> tanks = const [],
      List<GasSwitch> switches = const [],
    }) {
      return converter.convert(
        dive: _dive(profile: profile, tanks: tanks),
        profile: profile,
        gasSwitches: switches,
        levels: levels,
        planName: 'What if',
        defaults: _defaults(),
      );
    }

    int totalSeconds(DivePlanState s) =>
        s.segments.fold(0, (sum, seg) => sum + seg.durationSeconds);

    test('level 1 authors descent and bottom, leaving the ascent to the '
        'engine', () {
      final profile = _squareProfile();
      final result = run(profile, 1);

      // Descent to 30 m over the real descent time, then the 20 min hold at
      // 30 m. No ascent leg: the planner computes ascent and deco itself.
      expect(result.segments.length, 2);
      final descent = result.segments[0];
      final bottom = result.segments[1];
      expect(descent.targetDepth, 30);
      expect(descent.durationSeconds, closeTo(120, 10));
      expect(bottom.targetDepth, 30);
      expect(bottom.durationSeconds, closeTo(1200, 60));
      expect(result.sourceDiveId, 'dive-1');
    });

    test('copies the logged dive water type and altitude onto the plan', () {
      final profile = _squareProfile();
      final result = converter.convert(
        dive: _dive(
          profile: profile,
          waterType: WaterType.fresh,
          altitude: 1500,
        ),
        profile: profile,
        gasSwitches: const [],
        levels: 1,
        planName: 'What if',
        defaults: _defaults(),
      );
      expect(result.waterType, WaterType.fresh);
      expect(result.altitude, 1500);
    });

    test('keeps the conditions the seed tissues ended in', () {
      const previousDive = DiveEnvironment(surfacePressureBar: 0.7);
      final profile = _squareProfile();
      final result = converter.convert(
        dive: _dive(profile: profile),
        profile: profile,
        gasSwitches: const [],
        levels: 1,
        planName: 'What if',
        defaults: _defaults(),
        initialTissueEnvironment: previousDive,
      );
      expect(result.initialTissueEnvironment, previousDive);
    });

    test('bottom time is preserved at every detail level', () {
      final profile = _squareProfile();
      for (var levels = 1; levels <= 5; levels++) {
        final result = run(profile, levels);
        // The longest hold at 30 m is the bottom time; ramps in and out of
        // the bottom are short and never target exactly 30 m for long.
        final atBottom = result.segments
            .where((s) => s.targetDepth == 30)
            .map((s) => s.durationSeconds)
            .fold(0, (a, b) => a > b ? a : b);
        expect(atBottom, closeTo(1200, 60), reason: 'levels=$levels');
        expect(result.segments.last.targetDepth, 30, reason: 'levels=$levels');
      }
    });

    test('more detail never removes segments and only adds between them', () {
      final profile = _multilevelProfile();
      var previous = 0;
      for (var levels = 1; levels <= 5; levels++) {
        final result = run(profile, levels);
        expect(result.segments.length, greaterThanOrEqualTo(previous));
        previous = result.segments.length;
        for (final seg in result.segments) {
          expect(seg.durationSeconds, greaterThanOrEqualTo(30));
        }
        // The 25 m level (over half of max depth) is a working level and is
        // kept at every detail; the 12 m level reads as a stop and is left
        // for the engine to plan.
        expect(result.segments.any((s) => s.targetDepth == 25), isTrue);
        expect(result.segments.any((s) => s.targetDepth == 12), isFalse);
        expect(result.segments.last.targetDepth, 25);
        expect(
          totalSeconds(result),
          closeTo(1380, 90),
          reason: 'levels=$levels',
        );
      }
      // Level 1: descent, bottom at 40 m, ramp to 25 m, hold at 25 m.
      expect(run(profile, 1).segments.length, 4);
    });

    test('saw-tooth noise does not explode the segment count', () {
      final result = run(_sawToothProfile(), 5);
      expect(result.segments.length, lessThanOrEqualTo(6));
    });

    test('gas switch is a milestone at every level and changes the tank', () {
      final profile = _multilevelProfile();
      const backGas = DiveTank(
        id: 'back',
        gasMix: GasMix(o2: 21, he: 0),
        role: TankRole.backGas,
        order: 0,
      );
      const deco = DiveTank(
        id: 'deco',
        gasMix: GasMix(o2: 50, he: 0),
        role: TankRole.deco,
        order: 1,
      );
      // Switch gas on arrival at the 25 m level, timestamp 780.
      final switches = [
        GasSwitch(
          id: 'sw1',
          diveId: 'dive-1',
          timestamp: 780,
          tankId: deco.id,
          createdAt: DateTime.now(),
        ),
      ];

      for (var levels = 1; levels <= 5; levels++) {
        final result = run(
          profile,
          levels,
          tanks: [backGas, deco],
          switches: switches,
        );
        expect(result.tanks.map((t) => t.id), containsAll(['back', 'deco']));
        expect(result.segments.first.tankId, 'back');
        var elapsed = 0;
        for (final seg in result.segments) {
          expect(
            seg.tankId,
            elapsed >= 780 ? 'deco' : 'back',
            reason: 'levels=$levels elapsed=$elapsed',
          );
          elapsed += seg.durationSeconds;
        }
        expect(result.segments.any((s) => s.tankId == 'deco'), isTrue);
      }
    });

    test('a gas switch between samples is a waypoint at its exact time', () {
      // Samples are 10 s apart, so 785 falls between two of them. Snapping it
      // to the nearer sample would move the switch by up to half an interval
      // and charge that slice of the dive to the wrong tank.
      final profile = _multilevelProfile();
      final switches = [
        GasSwitch(
          id: 'sw1',
          diveId: 'dive-1',
          timestamp: 785,
          tankId: 'deco',
          createdAt: DateTime.now(),
        ),
      ];

      for (var levels = 1; levels <= 5; levels++) {
        final points = converter.breakpoints(
          profile: profile,
          gasSwitches: switches,
          levels: levels,
        );
        expect(
          points.map((p) => p.timeSeconds),
          contains(785),
          reason: 'levels=$levels',
        );
      }
    });

    test('an off-sample switch charges every leg to the tank truly in use', () {
      final profile = _multilevelProfile();
      const backGas = DiveTank(
        id: 'back',
        gasMix: GasMix(o2: 21, he: 0),
        role: TankRole.backGas,
        order: 0,
      );
      const deco = DiveTank(
        id: 'deco',
        gasMix: GasMix(o2: 50, he: 0),
        role: TankRole.deco,
        order: 1,
      );
      final switches = [
        GasSwitch(
          id: 'sw1',
          diveId: 'dive-1',
          timestamp: 785,
          tankId: deco.id,
          createdAt: DateTime.now(),
        ),
      ];

      for (var levels = 1; levels <= 5; levels++) {
        final result = run(
          profile,
          levels,
          tanks: [backGas, deco],
          switches: switches,
        );
        var elapsed = 0;
        for (final seg in result.segments) {
          expect(
            seg.tankId,
            elapsed >= 785 ? 'deco' : 'back',
            reason: 'levels=$levels elapsed=$elapsed',
          );
          elapsed += seg.durationSeconds;
        }
        // The switch is a segment boundary, so no leg straddles it.
        expect(result.segments.any((s) => s.tankId == 'deco'), isTrue);
      }
    });

    test('breakpoints match the segments the plan is built from', () {
      final profile = _multilevelProfile();
      final points = converter.breakpoints(
        profile: profile,
        gasSwitches: const [],
        levels: 3,
      );
      final result = run(profile, 3);
      expect(points.length, result.segments.length + 1);
      expect(points.first.timeSeconds, 0);
      expect(points.first.depth, 0);
    });

    test('reuses the defaults passed in rather than inventing new ones', () {
      final defaults = _defaults().copyWith(
        gfLow: 20,
        gfHigh: 85,
        sacRate: 18.5,
        descentRate: 15,
      );
      final result = converter.convert(
        dive: _dive(profile: _squareProfile()),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: defaults,
      );
      expect(result.gfLow, 20);
      expect(result.gfHigh, 85);
      expect(result.sacRate, 18.5);
      expect(result.descentRate, 15);
    });

    test(
      'usedTankIds keeps the first tank, switch targets and drained tanks',
      () {
        const back = DiveTank(id: 'back', role: TankRole.backGas, order: 0);
        const deco = DiveTank(id: 'deco', role: TankRole.deco, order: 1);
        const spare = DiveTank(
          id: 'spare',
          role: TankRole.deco,
          order: 2,
          startPressure: 200,
          endPressure: 200,
        );
        const drained = DiveTank(
          id: 'drained',
          role: TankRole.stage,
          order: 3,
          startPressure: 200,
          endPressure: 120,
        );
        final dive = _dive(
          profile: _squareProfile(),
          tanks: [back, deco, spare, drained],
        );
        final used = DiveToPlanConverter.usedTankIds(dive, [
          GasSwitch(
            id: 'sw',
            diveId: dive.id,
            timestamp: 600,
            tankId: 'deco',
            createdAt: DateTime.now(),
          ),
        ]);
        expect(used, {'back', 'deco', 'drained'});
      },
    );

    test('unused cylinders are left out and logged GF is applied', () {
      const back = DiveTank(id: 'back', role: TankRole.backGas, order: 0);
      const spare = DiveTank(
        id: 'spare',
        role: TankRole.deco,
        order: 1,
        startPressure: 200,
        endPressure: 200,
      );
      final dive = Dive(
        id: 'dive-gf',
        dateTime: DateTime(2026, 1, 1, 9),
        profile: _squareProfile(),
        tanks: const [back, spare],
        gradientFactorLow: 35,
        gradientFactorHigh: 75,
      );
      final result = converter.convert(
        dive: dive,
        profile: dive.profile,
        gasSwitches: const [],
        levels: 2,
        planName: 'Replan',
        defaults: _defaults(),
      );
      expect(result.tanks.map((t) => t.id), ['back']);
      expect(result.gfLow, 35);
      expect(result.gfHigh, 75);
    });

    test('empty profile yields no segments but still a valid plan', () {
      final result = run(const [], 3);
      expect(result.segments, isEmpty);
      expect(result.sourceDiveId, 'dive-1');
    });
  });

  group('throughTimestamp', () {
    test(
      'authors through a sample in the ascent and keeps the ascent so far',
      () {
        final profile = _squareProfile();
        final points = const DiveToPlanConverter().breakpoints(
          profile: profile,
          gasSwitches: const [],
          levels: 3,
          throughTimestamp: 1500,
        );
        // 1500 s is 180 s into a 300 s ascent from 30 m: 30 * (1 - 0.6) = 12 m.
        expect(points.last.timeSeconds, 1500);
        expect(points.last.depth, 12);
        // The bottom hold is still present before it.
        expect(points.any((p) => p.depth == 30), isTrue);
      },
    );

    test(
      'without throughTimestamp the trim rule still ends on the bottom hold',
      () {
        final points = const DiveToPlanConverter().breakpoints(
          profile: _squareProfile(),
          gasSwitches: const [],
          levels: 3,
        );
        // The trim rule folds a tail that barely left the level back onto it,
        // keeping the tail's time, so the plan ends on the level well before
        // the sample a through-timestamp caller would reach.
        expect(points.last.depth, 30);
        expect(points.last.timeSeconds, lessThan(1500));
      },
    );

    test('a branch on a drifting bottom ends at the branch depth', () {
      // Descent to 40 m, then a bottom drifting up to 37 m (all within the
      // 90% bottom band), then the ascent. At level 1 the bottom is one hold,
      // but the plan must still end where the diver was at the branch.
      final profile = <DiveProfilePoint>[];
      for (var t = 0; t <= 120; t += 10) {
        profile.add(DiveProfilePoint(timestamp: t, depth: 40 * t / 120));
      }
      for (var t = 130; t <= 1320; t += 10) {
        profile.add(
          DiveProfilePoint(timestamp: t, depth: 40 - 3 * (t - 120) / 1200),
        );
      }
      for (var t = 1330; t <= 1620; t += 10) {
        profile.add(
          DiveProfilePoint(timestamp: t, depth: 37 * (1 - (t - 1320) / 300)),
        );
      }
      final points = const DiveToPlanConverter().breakpoints(
        profile: profile,
        gasSwitches: const [],
        levels: 1,
        throughTimestamp: 1320,
      );
      expect(points.last.timeSeconds, 1320);
      expect(points.last.depth, 37);
    });

    test('a timestamp in the descent authors the descent only', () {
      final points = const DiveToPlanConverter().breakpoints(
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 3,
        throughTimestamp: 60,
      );
      expect(points.last.timeSeconds, 60);
      expect(points.last.depth, 15);
      expect(points.length, 2);
    });

    test('the first sample yields no segments', () {
      final dive = _dive(profile: _squareProfile());
      final state = const DiveToPlanConverter().convert(
        dive: dive,
        profile: dive.profile,
        gasSwitches: const [],
        levels: 3,
        planName: 'p',
        defaults: _defaults(),
        throughTimestamp: 0,
      );
      expect(state.segments, isEmpty);
    });

    test('segment durations sum to the branch time', () {
      final dive = _dive(profile: _squareProfile());
      final state = const DiveToPlanConverter().convert(
        dive: dive,
        profile: dive.profile,
        gasSwitches: const [],
        levels: 3,
        planName: 'p',
        defaults: _defaults(),
        throughTimestamp: 1500,
      );
      final total = state.segments.fold<int>(
        0,
        (a, s) => a + s.durationSeconds,
      );
      expect(total, 1500);
      expect(state.segments.last.targetDepth, 12);
    });
  });

  // A plan never holds a surface supply hose (issue #5753): it plans the
  // hose's gas on a stand-in cylinder, the size a new plan starts with.
  group('a surface supply hose', () {
    const hose = DiveTank(
      id: 'hose',
      gasMix: GasMix(o2: 32),
      role: TankRole.surfaceSupply,
      order: 0,
    );
    // Carried and not breathed: no pressure drop, no switch.
    const bailout = DiveTank(
      id: 'bail',
      volume: 5.7,
      startPressure: 200,
      endPressure: 200,
      gasMix: GasMix(o2: 50),
      role: TankRole.bailout,
      order: 1,
    );

    test('plans the hose\'s gas on a back gas stand-in', () {
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [hose]),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      final standIn = result.tanks.single;
      expect(standIn.role, TankRole.backGas);
      // Sized to the dive, never below a new plan's cylinder.
      expect(standIn.volume, greaterThanOrEqualTo(11.1));
      expect(standIn.gasMix, const GasMix(o2: 32));
      expect(result.segments.map((s) => s.tankId).toSet(), {standIn.id});
    });

    test('an unused bailout stays out: the hose\'s gas starts the plan', () {
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [hose, bailout]),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      expect(result.tanks.map((t) => t.role), [TankRole.backGas]);
      expect(result.segments.map((s) => s.gasMix).toSet(), {
        const GasMix(o2: 32),
      });
    });

    test('a bailout listed first still does not start the plan', () {
      final result = converter.convert(
        dive: _dive(
          profile: _squareProfile(),
          tanks: [bailout.copyWith(order: 0), hose.copyWith(order: 1)],
        ),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      expect(result.tanks.map((t) => t.id), ['hose']);
      expect(result.segments.map((s) => s.gasMix).toSet(), {
        const GasMix(o2: 32),
      });
    });

    test('the stand-in is a new plan\'s cylinder, not the open plan\'s', () {
      // The What-if passes the planner's open plan as its defaults.
      final open = _defaults().copyWith(
        tanks: const [
          DiveTank(
            id: 'dil',
            volume: 3,
            startPressure: 200,
            gasMix: GasMix(o2: 21),
            role: TankRole.diluent,
          ),
        ],
      );
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [hose]),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: open,
      );

      expect(result.tanks.single.volume, isNot(3));
      expect(result.tanks.single.volume, greaterThanOrEqualTo(11.1));
    });

    test('a long hose dive\'s stand-in never runs short', () {
      // 100 minutes at 8 m: the hose's gas came from the surface, so the
      // plan must not warn that it runs out. The dive as logged fits in the
      // stand-in's first third, leaving the reserve and a longer replan.
      final profile = _squareProfile(
        descentSeconds: 60,
        bottomSeconds: 5880,
        depth: 8,
        ascentSeconds: 60,
      );
      final result = converter.convert(
        dive: _dive(profile: profile, tanks: const [hose]),
        profile: profile,
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults().copyWith(sacRate: 18),
      );

      final standIn = result.tanks.single;
      final capacity = standIn.volume! * standIn.startPressure!;
      // 18 L/min at about 1.8 bar for 100 minutes.
      expect(capacity, greaterThanOrEqualTo(3 * 18 * 1.8 * 100));
    });

    test('a short shallow hose dive keeps a new plan\'s cylinder', () {
      final profile = _squareProfile(
        descentSeconds: 30,
        bottomSeconds: 600,
        depth: 5,
        ascentSeconds: 30,
      );
      final result = converter.convert(
        dive: _dive(profile: profile, tanks: const [hose]),
        profile: profile,
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults().copyWith(sacRate: 15),
      );

      expect(result.tanks.single.volume, 11.1);
    });

    test('a recorded switch to the bailout still moves to it', () {
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [hose, bailout]),
        profile: _squareProfile(),
        gasSwitches: [
          GasSwitch(
            id: 'g1',
            diveId: 'dive-1',
            timestamp: 600,
            tankId: 'bail',
            createdAt: DateTime(2026),
          ),
        ],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      expect(result.tanks.map((t) => t.id), containsAll(['bail']));
      expect(result.segments.first.gasMix, const GasMix(o2: 32));
      expect(result.segments.last.gasMix, const GasMix(o2: 50));
    });
  });

  // A plan holds breathing gas only (issue #4243).
  group('a suit inflation bottle', () {
    const suit = DiveTank(
      id: 'suit',
      volume: 0.85,
      startPressure: 200,
      endPressure: 120,
      gasMix: GasMix(o2: 21),
      role: TankRole.suitInflation,
      order: 0,
    );
    const back = DiveTank(
      id: 'back',
      volume: 11.1,
      startPressure: 200,
      endPressure: 80,
      gasMix: GasMix(o2: 21),
      role: TankRole.backGas,
      order: 1,
    );
    const ean50 = DiveTank(
      id: 'deco',
      volume: 5.5,
      gasMix: GasMix(o2: 50),
      role: TankRole.deco,
      order: 2,
    );

    test('is left out of the What-if plan, dropped and listed first', () {
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [suit, back]),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      expect(result.tanks.map((t) => t.id), ['back']);
      expect(result.segments.map((s) => s.tankId).toSet(), {'back'});
    });

    test('a switch to it counts as the breathing cylinder on its mix', () {
      final dive = _dive(
        profile: _squareProfile(),
        tanks: const [suit, back, ean50],
      );
      final switches = [
        GasSwitch(
          id: 'g1',
          diveId: 'dive-1',
          timestamp: 600,
          tankId: 'suit',
          createdAt: DateTime(2026),
        ),
      ];

      expect(DiveToPlanConverter.usedTankIds(dive, switches), {'back'});
    });

    test('a dive with only the bottle plans on the defaults', () {
      final result = converter.convert(
        dive: _dive(profile: _squareProfile(), tanks: const [suit]),
        profile: _squareProfile(),
        gasSwitches: const [],
        levels: 2,
        planName: 'What if',
        defaults: _defaults(),
      );

      expect(result.tanks.map((t) => t.id), ['default-tank']);
    });
  });
}
