import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_memo.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_run.dart';

/// An input built from fresh lists each time, as every rebuild builds one, so
/// two calls are equal by value and never by identity. [changed] replaces the
/// named fields.
ProfileAnalysisInput _input([Map<String, Object> changed = const {}]) {
  T value<T>(String field, T fallback) => (changed[field] ?? fallback) as T;
  return ProfileAnalysisInput(
    diveId: value('diveId', 'd1'),
    gfLow: value('gfLow', 0.3),
    gfHigh: value('gfHigh', 0.7),
    ppO2WarningThreshold: value('ppO2WarningThreshold', 1.4),
    ppO2CriticalThreshold: value('ppO2CriticalThreshold', 1.6),
    cnsWarningThreshold: value('cnsWarningThreshold', 80),
    ascentRateWarning: value('ascentRateWarning', 9.0),
    ascentRateCritical: value('ascentRateCritical', 12.0),
    lastStopDepth: value('lastStopDepth', 3.0),
    decoStopIncrement: value('decoStopIncrement', 3.0),
    depths: value('depths', [0.0, 30.0, 0.0]),
    timestamps: value('timestamps', [0, 600, 1200]),
    o2Fraction: value('o2Fraction', 0.21),
    heFraction: value('heFraction', 0.0),
    startCns: value('startCns', 0.0),
    pressures: value('pressures', [200.0, 120.0, 60.0]),
    consumptionPressures: value('consumptionPressures', [200.0, 130.0, 60.0]),
    diveMode: value('diveMode', DiveMode.oc),
    setpointHigh: value('setpointHigh', 1.3),
    setpointLow: value('setpointLow', 0.7),
    scrInjectionRate: value('scrInjectionRate', 10.0),
    scrSupplyO2Percent: value('scrSupplyO2Percent', 50.0),
    scrVo2: value('scrVo2', 1.3),
    startCompartments: value('startCompartments', _compartments(0.75)),
    startOtu: value('startOtu', 0.0),
    gasSegments: value('gasSegments', [_segment(0.79)]),
    ascentGases: value('ascentGases', [_gas(56)]),
    ascentMaxPpO2: value('ascentMaxPpO2', 1.6),
    rebreatherPpO2Curve: value('rebreatherPpO2Curve', [1.0, 1.2, 1.0]),
    environment: value(
      'environment',
      const DiveEnvironment(surfacePressureBar: 1.0),
    ),
    cnsCalculationMethod: value(
      'cnsCalculationMethod',
      CnsCalculationMethod.values.first,
    ),
    gtrReserveBar: value('gtrReserveBar', 50.0),
  );
}

// Not const, so equal values are separate objects.
List<TissueCompartment> _compartments(double n2) => [
  for (var number = 1; number <= 16; number++)
    TissueCompartment(
      compartmentNumber: number,
      halfTimeN2: 5,
      halfTimeHe: 1.88,
      mValueAN2: 1.1696,
      mValueBN2: 0.5578,
      mValueAHe: 1.6189,
      mValueBHe: 0.4770,
      currentPN2: n2,
    ),
];

ProfileGasSegment _segment(double fN2) =>
    ProfileGasSegment(startTimestamp: 0, fN2: fN2, fHe: 0);

AvailableGas _gas(double mod) =>
    AvailableGas(fN2: 0.79, fHe: 0, maxPpO2Mod: mod);

/// One different value for each field.
final _changes = <String, Object>{
  'diveId': 'd2',
  'gfLow': 0.4,
  'gfHigh': 0.8,
  'ppO2WarningThreshold': 1.3,
  'ppO2CriticalThreshold': 1.5,
  'cnsWarningThreshold': 70,
  'ascentRateWarning': 8.0,
  'ascentRateCritical': 11.0,
  'lastStopDepth': 6.0,
  'decoStopIncrement': 1.0,
  'depths': [0.0, 31.0, 0.0],
  'timestamps': [0, 601, 1200],
  'o2Fraction': 0.32,
  'heFraction': 0.1,
  'startCns': 5.0,
  'pressures': [200.0, 121.0, 60.0],
  'consumptionPressures': [200.0, 131.0, 60.0],
  'diveMode': DiveMode.ccr,
  'setpointHigh': 1.2,
  'setpointLow': 0.8,
  'scrInjectionRate': 11.0,
  'scrSupplyO2Percent': 40.0,
  'scrVo2': 1.0,
  'startCompartments': _compartments(0.9),
  'startOtu': 12.0,
  'gasSegments': [_segment(0.68)],
  'ascentGases': [_gas(40)],
  'ascentMaxPpO2': 1.5,
  'rebreatherPpO2Curve': [1.0, 1.1, 1.0],
  'environment': const DiveEnvironment(surfacePressureBar: 0.8),
  'cnsCalculationMethod': CnsCalculationMethod.values.last,
  'gtrReserveBar': 40.0,
};

void main() {
  const whole = (computerId: null, sourceId: null, perSource: false);
  const secondary = (computerId: 'c2', sourceId: 's2', perSource: true);

  /// A memo whose runs finish only when their completer does.
  (ProfileAnalysisMemo, List<Completer<ProfileAnalysis>>) makeMemo() {
    final runs = <Completer<ProfileAnalysis>>[];
    final memo = ProfileAnalysisMemo((_) {
      final run = Completer<ProfileAnalysis>();
      runs.add(run);
      return run.future;
    }, isInUse: () => false);
    return (memo, runs);
  }

  ProfileAnalysis analysis() => runProfileAnalysis(_input());

  group('ProfileAnalysisInput', () {
    test('two inputs with the same values are equal', () {
      expect(_input(), _input());
    });

    test('every field takes part in equality', () {
      expect(_changes.length, _input().props.length);
      for (final MapEntry(:key, :value) in _changes.entries) {
        expect(_input({key: value}), isNot(_input()), reason: key);
      }
    });
  });

  group('ProfileAnalysisMemo', () {
    test('an equal input joins the run under way', () async {
      final (memo, runs) = makeMemo();
      final first = memo.analyze(whole, _input());
      final second = memo.analyze(whole, _input());
      expect(runs, hasLength(1));

      final result = analysis();
      runs.single.complete(result);
      expect(await first, same(result));
      expect(await second, same(result));
    });

    test('an equal input reuses a finished run', () async {
      final (memo, runs) = makeMemo();
      final first = memo.analyze(whole, _input());
      runs.single.complete(analysis());
      await first;

      expect(await memo.analyze(whole, _input()), same(await first));
      expect(runs, hasLength(1));
    });

    test('a changed input runs again and replaces the last', () {
      final (memo, runs) = makeMemo();
      memo.analyze(whole, _input());
      memo.analyze(whole, _input({'gfHigh': 0.8}));
      expect(runs, hasLength(2));

      memo.analyze(whole, _input({'gfHigh': 0.8}));
      expect(runs, hasLength(2));
      memo.analyze(whole, _input());
      expect(runs, hasLength(3), reason: 'only the latest is kept');
    });

    test('the sources of a dive do not displace each other', () {
      final (memo, runs) = makeMemo();
      memo.analyze(whole, _input());
      memo.analyze(secondary, _input({'gfHigh': 0.8}));
      memo.analyze(whole, _input());
      memo.analyze(secondary, _input({'gfHigh': 0.8}));
      expect(runs, hasLength(2));
    });

    test('a failed run reaches its caller and is tried again', () async {
      final (memo, runs) = makeMemo();
      final failed = memo.analyze(whole, _input());
      runs.single.completeError(StateError('isolate died'));
      await expectLater(failed, throwsStateError);

      final retried = memo.analyze(whole, _input());
      expect(runs, hasLength(2));
      runs.last.complete(analysis());
      await retried;
    });

    test('a late failure leaves the run that replaced it', () async {
      final (memo, runs) = makeMemo();
      final replaced = memo.analyze(whole, _input());
      memo.analyze(whole, _input({'gfHigh': 0.8}));
      runs.first.completeError(StateError('isolate died'));
      await expectLater(replaced, throwsStateError);

      memo.analyze(whole, _input({'gfHigh': 0.8}));
      expect(runs, hasLength(2));
    });
  });
}
