import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/gas_calculators/domain/rmv_calculation.dart';

DiveTank _tank(
  String id, {
  TankRole role = TankRole.backGas,
  double? volume = 12,
  double? start = 200,
  double? end = 50,
  GasMix gasMix = const GasMix(),
}) => DiveTank(
  id: id,
  role: role,
  volume: volume,
  startPressure: start,
  endPressure: end,
  gasMix: gasMix,
);

/// [tank] with [minutes] breathed from it at the surface after the dive.
DiveTank _surfaced(DiveTank tank, int minutes) =>
    tank.copyWith(surfaceBreathingDuration: Duration(minutes: minutes));

Dive _dive(
  List<DiveTank> tanks, {
  DiveMode diveMode = DiveMode.oc,
  double? avgDepth = 15,
  Duration? runtime = const Duration(minutes: 45),
  double? surfacePressure,
  WaterType? waterType,
  List<DiveProfilePoint> profile = const [],
}) => Dive(
  id: 'd',
  dateTime: DateTime(2024),
  runtime: runtime,
  avgDepth: avgDepth,
  diveMode: diveMode,
  tanks: tanks,
  surfacePressure: surfacePressure,
  waterType: waterType,
  profile: profile,
);

RmvInputs _entered({
  double? volume = 12,
  double? start = 200,
  double? end = 50,
  double? minutes = 45,
  double? depth = 15,
}) => RmvInputs(
  cylinders: [RmvCylinder(volumeLiters: volume, startBar: start, endBar: end)],
  minutes: minutes,
  avgDepthMeters: depth,
);

void main() {
  test('12 L, 200 to 50 bar in 45 min at 15 m is 16 L/min', () {
    final result = computeRmv(_entered(), GasModel.ideal) as RmvResult;

    expect(result.litersUsed, 1800);
    expect(result.ambientBar, closeTo(2.5, 1e-9));
    expect(result.rmvLitersPerMin, closeTo(16, 1e-9));
    expect(result.sacBarPerMin, closeTo(150 / 45 / 2.5, 1e-9));
  });

  test('real gas gives a lower RMV than ideal gas', () {
    final ideal = computeRmv(_entered(), GasModel.ideal) as RmvResult;
    final real = computeRmv(_entered(), GasModel.real) as RmvResult;

    expect(real.rmvLitersPerMin, lessThan(ideal.rmvLitersPerMin));
  });

  test('a missing or unusable figure gives no rate', () {
    for (final inputs in [
      RmvInputs(),
      _entered(volume: null),
      _entered(volume: 0),
      _entered(start: null),
      _entered(end: null),
      _entered(minutes: null),
      _entered(minutes: 0),
      _entered(depth: null),
    ]) {
      expect(computeRmv(inputs, GasModel.ideal), isA<RmvIncomplete>());
    }
  });

  test('a pressure that does not fall is named as the problem', () {
    for (final inputs in [
      _entered(start: 50, end: 200),
      _entered(start: 200, end: 200),
    ]) {
      expect(computeRmv(inputs, GasModel.ideal), isA<RmvPressureNotFalling>());
    }
  });

  group('the untouched figures of a dive give its own rates', () {
    final dives = <String, Dive>{
      'one cylinder': _dive([_tank('a')]),
      'nitrox': _dive([_tank('a', gasMix: const GasMix(o2: 32))]),
      'trimix': _dive([_tank('a', gasMix: const GasMix(o2: 18, he: 45))]),
      'back gas and stage': _dive([
        _tank('a'),
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
      ]),
      'stage listed first': _dive([
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
        _tank('a'),
      ]),
      'sidemount pair sized once': _dive([
        _tank('l', role: TankRole.sidemountLeft, volume: 11.1),
        _tank('r', role: TankRole.sidemountRight, volume: null, end: 90),
      ]),
      'idle bailout without pressures': _dive([
        _tank('a'),
        _tank('b', role: TankRole.bailout, start: null, end: null),
      ]),
      'unsized back gas beside a sized stage': _dive([
        _tank('a', volume: null),
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
      ]),
      'unsized sidemount pair beside a sized stage': _dive([
        _tank('l', role: TankRole.sidemountLeft, volume: null),
        _tank('r', role: TankRole.sidemountRight, volume: null, end: 90),
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
      ]),
      'surface minutes': _dive([_surfaced(_tank('a'), 10)]),
      'surface minutes a transmitter did not log': _dive([
        _surfaced(_tank('a'), 10).copyWith(hasPressureSeries: true),
      ]),
      'surface minutes shared by a sidemount pair': _dive([
        _surfaced(_tank('l', role: TankRole.sidemountLeft), 10),
        _surfaced(_tank('r', role: TankRole.sidemountRight), 6),
      ]),
      // The SAC counts the back gas and its minutes, the RMV neither.
      'surface minutes on unsized back gas beside a sized stage': _dive([
        _surfaced(_tank('a', volume: null), 10),
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
      ]),
      // The other way round.
      'surface minutes on a sized stage beside unsized back gas': _dive([
        _tank('a', volume: null),
        _surfaced(_tank('b', role: TankRole.stage, volume: 7, end: 120), 10),
      ]),
      'suit inflation left out': _dive([
        _tank('a'),
        _tank('s', role: TankRole.suitInflation, volume: 1),
      ]),
      'altitude and fresh water': _dive(
        [_tank('a')],
        surfacePressure: 0.8,
        waterType: WaterType.fresh,
      ),
      'surface time in the profile': _dive(
        [_tank('a')],
        profile: [
          const DiveProfilePoint(timestamp: 0, depth: 0),
          const DiveProfilePoint(timestamp: 60, depth: 15),
          const DiveProfilePoint(timestamp: 1800, depth: 15),
          const DiveProfilePoint(timestamp: 1860, depth: 0),
          const DiveProfilePoint(timestamp: 2700, depth: 0),
        ],
      ),
    };

    for (final MapEntry(key: name, value: dive) in dives.entries) {
      for (final model in GasModel.values) {
        test('$name, ${model.name}', () {
          final result =
              computeRmv(RmvInputs.fromDive(dive), model) as RmvResult;

          expect(dive.rmvFor(model), isNotNull);
          expect(result.rmvLitersPerMin, closeTo(dive.rmvFor(model)!, 1e-9));
          expect(result.sacBarPerMin, closeTo(dive.sac!, 1e-9));
        });
      }
    }
  });

  test('a rebreather dive and an Avelo Hydrotank give no rate', () {
    final rebreather = RmvInputs.fromDive(
      _dive([_tank('a')], diveMode: DiveMode.ccr),
    );
    final hydrotank = RmvInputs.fromDive(
      _dive([_tank('a', role: TankRole.hydrotank)]),
    );

    expect(
      (computeRmv(rebreather, GasModel.ideal) as RmvBlocked).reason,
      RmvBlock.rebreather,
    );
    expect(
      (computeRmv(hydrotank, GasModel.ideal) as RmvBlocked).reason,
      RmvBlock.unmeasuredCylinder,
    );
  });

  test('a surface-supplied dive is not called a Hydrotank dive', () {
    final hose = _tank('h', role: TankRole.surfaceSupply, volume: null);
    for (final tanks in [
      [hose],
      [_tank('a', role: TankRole.bailout), hose],
    ]) {
      final outcome = computeRmv(
        RmvInputs.fromDive(_dive(tanks)),
        GasModel.ideal,
      );
      expect((outcome as RmvBlocked).reason, RmvBlock.surfaceSupply);
    }
  });

  test('typed figures count as air, a logged cylinder has its own mix', () {
    const trimix = GasMix(o2: 18, he: 45);

    expect(_entered().countsAsAir, isTrue);
    expect(
      RmvInputs.fromDive(_dive([_tank('a', gasMix: trimix)])).countsAsAir,
      isFalse,
    );
    // A dive without a cylinder leaves it to be typed.
    expect(RmvInputs.fromDive(_dive(const [])).countsAsAir, isTrue);

    final typed = computeRmv(_entered(), GasModel.real) as RmvResult;
    final air =
        computeRmv(RmvInputs.fromDive(_dive([_tank('a')])), GasModel.real)
            as RmvResult;
    expect(typed.rmvLitersPerMin, closeTo(air.rmvLitersPerMin, 1e-9));
  });

  test('a rated pressure of 0 is read as not known', () {
    final inputs = RmvInputs.fromDive(
      _dive([_tank('a').copyWith(workingPressure: 0)]),
    );

    expect(inputs.cylinders.single.workingPressureBar, isNull);
  });

  test('a dive with gaps keeps what it has and can be completed', () {
    final noDepth = RmvInputs.fromDive(_dive([_tank('a')], avgDepth: null));
    expect(noDepth.minutes, 45);
    expect(noDepth.avgDepthMeters, isNull);
    expect(
      computeRmv(noDepth.withAvgDepth(15), GasModel.ideal),
      isA<RmvResult>(),
    );

    final noTank = RmvInputs.fromDive(_dive(const []));
    expect(noTank.cylinders, hasLength(1));
    expect(noTank.minutes, 45);
  });

  test('a figure removed from one of two cylinders clears the rate', () {
    final inputs = RmvInputs.fromDive(_dive([_tank('a'), _tank('b')]));
    final second = inputs.cylinders[1];

    expect(computeRmv(inputs, GasModel.ideal), isA<RmvResult>());
    for (final gap in [
      second.withPressures(start: 200, end: null),
      second.withPressures(start: null, end: 50),
      second.withSize(volumeLiters: null, workingPressureBar: null),
    ]) {
      expect(
        computeRmv(inputs.withCylinder(1, gap), GasModel.ideal),
        isA<RmvIncomplete>(),
      );
    }
  });

  test('an unused cylinder put back as logged is unused again', () {
    final inputs = RmvInputs.fromDive(
      _dive([
        _tank('a'),
        _tank('b', role: TankRole.bailout, start: null, end: null),
      ]),
    );
    RmvOutcome withPony(RmvCylinder pony) =>
        computeRmv(inputs.withCylinder(1, pony), GasModel.ideal);
    final started = inputs.cylinders[1].withPressures(start: 2, end: null);
    final resized = inputs.cylinders[1].withSize(
      volumeLiters: 7,
      workingPressureBar: null,
    );

    expect(withPony(started), isA<RmvIncomplete>());
    expect(
      withPony(started.withPressures(start: null, end: null)),
      isA<RmvResult>(),
    );
    expect(withPony(resized), isA<RmvIncomplete>());
    // Typed back, as a field rounded to 0.1 L gives it.
    expect(
      withPony(resized.withSize(volumeLiters: 11.96, workingPressureBar: null)),
      isA<RmvResult>(),
    );
  });

  test('a capacity typed for an unused cylinder needs a working pressure', () {
    final inputs = RmvInputs.fromDive(
      _dive([_tank('a'), _tank('b', role: TankRole.stage, volume: null)]),
    );
    final stage = inputs.cylinders[1];
    RmvOutcome withStage(RmvCylinder cylinder) =>
        computeRmv(inputs.withCylinder(1, cylinder), GasModel.ideal);
    final typed = stage.withSize(
      volumeLiters: null,
      workingPressureBar: null,
      ratedCuft: 80,
    );

    expect(withStage(stage), isA<RmvResult>());
    expect(typed.idle, isFalse);
    expect(typed.isIncomplete, isTrue);
    expect(withStage(typed), isA<RmvIncomplete>());
    // The capacity cleared again leaves the cylinder as logged.
    final cleared = typed.withSize(
      volumeLiters: null,
      workingPressureBar: null,
    );
    expect(cleared.idle, isTrue);
    expect(withStage(cleared), isA<RmvResult>());
  });

  test('cylinders that all lack a size have to be completed one by one', () {
    var inputs = RmvInputs.fromDive(
      _dive([
        _tank('a', volume: null),
        _tank('b', role: TankRole.stage, volume: null),
        _tank('c', role: TankRole.deco, volume: null, start: null, end: null),
      ]),
    );
    RmvInputs sized(int i) => inputs.withCylinder(
      i,
      inputs.cylinders[i].withSize(volumeLiters: 12, workingPressureBar: null),
    );

    inputs = sized(0);
    expect(computeRmv(inputs, GasModel.ideal), isA<RmvIncomplete>());
    inputs = sized(1);
    final result = computeRmv(inputs, GasModel.ideal) as RmvResult;
    expect(result.litersUsed, 3600);
  });

  RmvInputs sized(RmvInputs inputs, int i, double? liters) =>
      inputs.withCylinder(
        i,
        inputs.cylinders[i].withSize(
          volumeLiters: liters,
          workingPressureBar: null,
        ),
      );

  test('a size filled in counts the surface minutes of its cylinder', () {
    Dive dive(double? volume) =>
        _dive([_surfaced(_tank('a', volume: volume), 10)]);
    final inputs = sized(RmvInputs.fromDive(dive(null)), 0, 12);
    final result = computeRmv(inputs, GasModel.ideal) as RmvResult;

    expect(inputs.minutes, 45);
    expect(inputs.surfaceMinutes, 10);
    expect(
      result.rmvLitersPerMin,
      closeTo(dive(12).rmvFor(GasModel.ideal)!, 1e-9),
    );
    expect(result.sacBarPerMin, closeTo(dive(12).sac!, 1e-9));
  });

  test('surface minutes follow an unused cylinder that is completed', () {
    Dive dive(double? volume) => _dive([
      _surfaced(_tank('a', volume: volume), 10),
      _tank('b', role: TankRole.stage, volume: 7, end: 120),
    ]);
    final chosen = RmvInputs.fromDive(dive(null));
    expect(chosen.surfaceMinutes, 0);

    final completed = sized(chosen, 0, 12);
    final result = computeRmv(completed, GasModel.ideal) as RmvResult;
    expect(completed.surfaceMinutes, 10);
    // Time and depth stay those under water.
    expect(completed.minutes, 45);
    expect(completed.avgDepthMeters, 15);
    expect(
      result.rmvLitersPerMin,
      closeTo(dive(12).rmvFor(GasModel.ideal)!, 1e-9),
    );

    expect(sized(completed, 0, null).surfaceMinutes, 0);
  });

  // The corrected depth or time used to be applied to the minutes breathed at
  // the surface as well, which made the rate too low.
  test('a corrected time or depth gives the rates of the corrected dive', () {
    Dive dive({double depth = 15, int minutes = 45}) => _dive(
      [
        _surfaced(_tank('a'), 10),
        _tank('b', role: TankRole.stage, volume: 7, end: 120),
      ],
      avgDepth: depth,
      runtime: Duration(minutes: minutes),
    );
    final chosen = RmvInputs.fromDive(dive());
    expect(chosen.minutes, 45);
    expect(chosen.avgDepthMeters, 15);

    for (final (corrected, logged) in [
      (chosen.withAvgDepth(16), dive(depth: 16)),
      (chosen.withMinutes(50), dive(minutes: 50)),
      (chosen.withMinutes(50).withAvgDepth(16), dive(depth: 16, minutes: 50)),
    ]) {
      final result = computeRmv(corrected, GasModel.ideal) as RmvResult;
      expect(
        result.rmvLitersPerMin,
        closeTo(logged.rmvFor(GasModel.ideal)!, 1e-9),
      );
      expect(result.sacBarPerMin, closeTo(logged.sac!, 1e-9));
    }
  });

  test('a time or depth the dive lacks counts its surface minutes too', () {
    Dive dive({double? depth = 15, Duration? time}) =>
        _dive([_surfaced(_tank('a'), 10)], avgDepth: depth, runtime: time);
    const time = Duration(minutes: 45);
    final expected = dive(time: time).rmvFor(GasModel.ideal)!;

    for (final completed in [
      RmvInputs.fromDive(dive(depth: null, time: time)).withAvgDepth(15),
      RmvInputs.fromDive(dive()).withMinutes(45),
    ]) {
      final result = computeRmv(completed, GasModel.ideal) as RmvResult;
      expect(result.rmvLitersPerMin, closeTo(expected, 1e-9));
    }
  });

  test('the steps of a dive with surface minutes add up to its RMV', () {
    final result =
        computeRmv(
              RmvInputs.fromDive(_dive([_surfaced(_tank('a'), 10)])),
              GasModel.ideal,
            )
            as RmvResult;

    expect(result.minutes, 45);
    expect(result.surfaceMinutes, 10);
    expect(
      result.litersUsed /
          (result.minutes * result.ambientBar +
              result.surfaceMinutes * result.surfaceBar),
      closeTo(result.rmvLitersPerMin, 1e-9),
    );
  });

  test('swapped pressures are named beside an idle cylinder', () {
    final inputs = RmvInputs.fromDive(
      _dive([
        _tank('a'),
        _tank('b', role: TankRole.stage, start: null, end: null),
      ]),
    );
    final swapped = inputs.cylinders[0].withPressures(start: 50, end: 200);

    expect(
      computeRmv(inputs.withCylinder(0, swapped), GasModel.ideal),
      isA<RmvPressureNotFalling>(),
    );
  });

  test('entered surface minutes count without a logged average depth', () {
    const profile = [
      DiveProfilePoint(timestamp: 0, depth: 15),
      DiveProfilePoint(timestamp: 1800, depth: 15),
    ];
    Dive dive(double? avgDepth) => _dive(
      [
        _tank(
          'a',
        ).copyWith(surfaceBreathingDuration: const Duration(minutes: 10)),
      ],
      avgDepth: avgDepth,
      runtime: const Duration(minutes: 30),
      profile: profile,
    );

    final logged = RmvInputs.fromDive(dive(15));
    final fallback = RmvInputs.fromDive(dive(null));
    expect(logged.minutes, 30);
    expect(logged.surfaceMinutes, 10);
    expect(fallback.minutes, logged.minutes);
    expect(fallback.surfaceMinutes, logged.surfaceMinutes);
    expect(fallback.avgDepthMeters, closeTo(logged.avgDepthMeters!, 1e-9));
  });

  test('without a logged average depth the profile gives time and depth', () {
    final inputs = RmvInputs.fromDive(
      _dive(
        [_tank('a')],
        avgDepth: null,
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 60, depth: 15),
          DiveProfilePoint(timestamp: 1740, depth: 15),
          DiveProfilePoint(timestamp: 1800, depth: 0),
          DiveProfilePoint(timestamp: 2700, depth: 0),
        ],
      ),
    );

    expect(inputs.minutes, lessThan(31));
    expect(inputs.avgDepthMeters, greaterThan(13));
    expect(inputs.surfaceTimeLeftOut, isTrue);
  });
}
