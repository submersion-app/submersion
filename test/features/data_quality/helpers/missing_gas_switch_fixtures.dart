import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import 'quality_test_helpers.dart';

/// Shared by the missing gas switch detector's test files (issue #165).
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
