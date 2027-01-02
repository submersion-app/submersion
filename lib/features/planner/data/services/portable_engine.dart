import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

Map<String, dynamic> portableEngineMap(PlanEngineConfig config) => {
  'ppO2Working': config.ppO2Working,
  'ppO2Deco': config.ppO2Deco,
  'ppO2DecoBandsEnabled': config.ppO2DecoBandsEnabled,
  'ppO2DecoBand1': config.ppO2DecoBand1,
  'ppO2DecoBand2': config.ppO2DecoBand2,
  'ppO2DecoBand3': config.ppO2DecoBand3,
  'maxO2DepthEnabled': config.maxO2DepthEnabled,
  'maxO2DepthMeters': config.maxO2DepthMeters,
  'hypercapniaEnabled': config.hypercapniaEnabled,
  'hypercapniaFactor': config.hypercapniaFactor,
  'hypercapniaMinutes': config.hypercapniaMinutes,
  'ccrDiluentModPpO2': config.ccrDiluentModPpO2,
  'ccrSetpointLow': config.ccrSetpointLow,
  'ccrSetpointSwitchDepth': config.ccrSetpointSwitchDepth,
  'ccrAscentSetpointStages': [
    for (final stage in config.ccrAscentSetpointStages) stage.toJson(),
  ],
  'ccrSetpointHigh': config.ccrSetpointHigh,
  'cnsWarningThreshold': config.cnsWarningThreshold,
  'o2Narcotic': config.o2Narcotic,
  'endLimitMeters': config.endLimitMeters,
  'bestMixEndMeters': config.bestMixEndMeters,
  'otuLimit': config.otuLimit,
  'o2MetabolicRateLpm': config.o2MetabolicRateLpm,
  'loopVolumeLiters': config.loopVolumeLiters,
  'buddyFactor': config.buddyFactor,
  'scrInjectionRateLpm': config.scrInjectionRateLpm,
  'scrVo2Lpm': config.scrVo2Lpm,
  'pscrVo2Lpm': config.pscrVo2Lpm,
  'pscrRatio': config.pscrRatio,
  'cnsMethod': config.cnsMethod.name,
  'gasModel': config.gasModel.name,
  'descentRate': config.descentRate,
  'ascentRate': config.ascentRate,
  'intermediateAscentRate': config.intermediateAscentRate,
  'shallowAscentRate': config.shallowAscentRate,
  'finalAscentRate': config.finalAscentRate,
  'lastStopDepth': config.lastStopDepth,
  'gasSwitchStopSeconds': config.gasSwitchStopSeconds,
  'sacBottom': config.sacBottom,
  'sacDeco': config.sacDeco,
  'sacStressedFactor': config.sacStressedFactor,
  'problemSolvingMinutes': config.problemSolvingMinutes,
  'deviationDepthDelta': config.deviationDepthDelta,
  'deviationTimeMinutes': config.deviationTimeMinutes,
  'turnPressureRule': config.turnPressureRule?.name,
  'turnPressureFraction': config.turnPressureFraction,
  'airBreakPolicy': config.airBreakPolicy == null
      ? null
      : {
          'o2Seconds': config.airBreakPolicy!.o2Seconds,
          'breakSeconds': config.airBreakPolicy!.breakSeconds,
        },
  'gfLow': config.gfLow,
  'gfHigh': config.gfHigh,
  'bailoutGfLow': config.bailoutGfLow,
  'bailoutGfHigh': config.bailoutGfHigh,
  'reservePressure': config.reservePressure,
  'batteryReserveFraction': config.batteryReserveFraction,
  'walkSpeedMps': config.walkSpeedMps,
};

/// Reject incompatible snapshots rather than silently substituting local values.
PlanEngineConfig readPortableEngine(Object? raw) {
  const invalid = FormatException('Invalid or unsupported planner settings');
  if (raw is! Map<String, dynamic> ||
      !raw.keys.toSet().containsAll(
        portableEngineMap(const PlanEngineConfig()).keys,
      )) {
    throw invalid;
  }
  double number(String key, {bool zero = false}) {
    final n = raw[key];
    if (n is! num || !n.isFinite || n < 0 || (!zero && n == 0)) throw invalid;
    return n.toDouble();
  }

  int integer(String key, {bool zero = false}) {
    final n = raw[key];
    if (n is! int || n < 0 || (!zero && n == 0)) throw invalid;
    return n;
  }

  int? optionalInteger(String key, {bool zero = false}) {
    return raw[key] == null ? null : integer(key, zero: zero);
  }

  try {
    final stages = raw['ccrAscentSetpointStages'] as List;
    final air = raw['airBreakPolicy'] as Map?;
    if (air != null &&
        ((air['o2Seconds'] as int) <= 0 || (air['breakSeconds'] as int) <= 0)) {
      throw invalid;
    }
    return PlanEngineConfig(
      ppO2Working: number('ppO2Working'),
      ppO2Deco: number('ppO2Deco'),
      ppO2DecoBandsEnabled: raw['ppO2DecoBandsEnabled'] as bool,
      ppO2DecoBand1: number('ppO2DecoBand1'),
      ppO2DecoBand2: number('ppO2DecoBand2'),
      ppO2DecoBand3: number('ppO2DecoBand3'),
      maxO2DepthEnabled: raw['maxO2DepthEnabled'] as bool,
      maxO2DepthMeters: number('maxO2DepthMeters', zero: true),
      hypercapniaEnabled: raw['hypercapniaEnabled'] as bool,
      hypercapniaFactor: number('hypercapniaFactor'),
      hypercapniaMinutes: integer('hypercapniaMinutes'),
      ccrDiluentModPpO2: number('ccrDiluentModPpO2'),
      ccrSetpointLow: number('ccrSetpointLow'),
      ccrSetpointHigh: number('ccrSetpointHigh'),
      ccrSetpointSwitchDepth: number('ccrSetpointSwitchDepth', zero: true),
      ccrAscentSetpointStages: List.unmodifiable([
        for (final stage in stages)
          SetpointStage.fromJsonValue(stage) ?? (throw invalid),
      ]),
      cnsWarningThreshold: integer('cnsWarningThreshold'),
      o2Narcotic: raw['o2Narcotic'] as bool,
      endLimitMeters: number('endLimitMeters', zero: true),
      bestMixEndMeters: number('bestMixEndMeters', zero: true),
      otuLimit: number('otuLimit'),
      o2MetabolicRateLpm: number('o2MetabolicRateLpm'),
      loopVolumeLiters: number('loopVolumeLiters'),
      buddyFactor: number('buddyFactor'),
      scrInjectionRateLpm: number('scrInjectionRateLpm'),
      scrVo2Lpm: number('scrVo2Lpm'),
      pscrVo2Lpm: number('pscrVo2Lpm'),
      pscrRatio: number('pscrRatio'),
      cnsMethod: CnsCalculationMethod.values.byName(raw['cnsMethod'] as String),
      gasModel: GasModel.values.byName(raw['gasModel'] as String),
      descentRate: number('descentRate'),
      ascentRate: number('ascentRate'),
      intermediateAscentRate: number('intermediateAscentRate'),
      shallowAscentRate: number('shallowAscentRate'),
      finalAscentRate: number('finalAscentRate'),
      lastStopDepth: number('lastStopDepth'),
      gasSwitchStopSeconds: integer('gasSwitchStopSeconds', zero: true),
      sacBottom: number('sacBottom'),
      sacDeco: number('sacDeco'),
      sacStressedFactor: number('sacStressedFactor'),
      problemSolvingMinutes: integer('problemSolvingMinutes', zero: true),
      deviationDepthDelta: number('deviationDepthDelta', zero: true),
      deviationTimeMinutes: integer('deviationTimeMinutes', zero: true),
      turnPressureRule: raw['turnPressureRule'] == null
          ? null
          : domain.TurnPressureRule.values.byName(
              raw['turnPressureRule'] as String,
            ),
      turnPressureFraction: raw['turnPressureFraction'] == null
          ? null
          : number('turnPressureFraction', zero: true),
      airBreakPolicy: air == null
          ? null
          : AirBreakPolicy(
              o2Seconds: air['o2Seconds'] as int,
              breakSeconds: air['breakSeconds'] as int,
            ),
      gfLow: integer('gfLow', zero: true),
      gfHigh: integer('gfHigh'),
      bailoutGfLow: optionalInteger('bailoutGfLow', zero: true),
      bailoutGfHigh: optionalInteger('bailoutGfHigh'),
      reservePressure: number('reservePressure', zero: true),
      batteryReserveFraction: number('batteryReserveFraction', zero: true),
      walkSpeedMps: number('walkSpeedMps'),
    );
  } on ArgumentError {
    throw invalid;
  } on TypeError {
    throw invalid;
  }
}
