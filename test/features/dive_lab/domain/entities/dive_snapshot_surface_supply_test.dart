import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_lab/domain/entities/dive_snapshot.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_request.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// A surface supply hose is breathed but has no pressure (issue #5753): a
/// `.sublab` file keeps the hose in its breathing gas and leaves out any
/// series it kept from the cylinder it was converted from, so Dive Lab never
/// reads that series as the hose's gas use.
void main() {
  const back = DiveTank(
    id: 'back',
    gasMix: GasMix(o2: 32),
    role: TankRole.bailout,
  );
  const hose = DiveTank(id: 'hose', order: 1, role: TankRole.surfaceSupply);

  List<TankPressureSample> series(double bar) => [
    TankPressureSample(timestamp: 0, pressureBar: bar),
    TankPressureSample(timestamp: 600, pressureBar: bar - 10),
  ];

  test('a hose stays, its leftover series goes', () {
    final snapshot = DiveSnapshot.fromDive(
      dive: Dive(
        id: 'dive-1',
        dateTime: DateTime.utc(2026, 12, 20, 10),
        tanks: const [back, hose],
      ),
      profile: const [],
      gasSwitches: const [ScenarioGasSwitch(timestamp: 600, tankId: 'hose')],
      tankPressures: {'back': series(200), 'hose': series(180)},
    );

    expect(snapshot.tanks.map((t) => t.id), ['back', 'hose']);
    expect(snapshot.gasSwitches.single.tankId, 'hose');
    expect(snapshot.tankPressures.keys, ['back']);
  });

  test('a file that carries a hose series reads without it', () {
    // A .sublab written by an older build, or by hand, can still carry one.
    final json = DiveSnapshot(
      diveId: 'dive-1',
      diveDateTime: DateTime.utc(2026, 12, 20, 10),
      tanks: const [back, hose],
      gasSwitches: const [],
      tankPressures: {'back': series(200), 'hose': series(180)},
    ).toJson();
    final read = DiveSnapshot.fromJson(json);

    expect(read.tanks.map((t) => t.id), ['back', 'hose']);
    expect(read.tankPressures.keys, ['back']);
  });
}
