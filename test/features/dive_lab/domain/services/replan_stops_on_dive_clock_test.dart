import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_lab/domain/entities/dive_scenario.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_mode.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_request.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_settings.dart';
import 'package:submersion/features/dive_lab/domain/services/scenario_engine.dart';

import '../support/synthetic_dives.dart';

/// Issue #5187: a what-if's re-planned stops end on whole minutes of the
/// dive, as a plan's do (#5160), so its runtime table reads against a watch.
void main() {
  test('a re-plan branched off the minute leaves each stop on the minute', () {
    final dive = squareDive(depth: 45, bottomMinutes: 30);
    // 15′10″: ten seconds past a whole minute of the dive.
    const branchSeconds = 910;
    final outcome = const ScenarioEngine().run(
      ScenarioRequest(
        diveId: 'd',
        depths: dive.depths,
        timestamps: dive.timestamps,
        diveMode: DiveMode.oc,
        tanks: dive.tanks,
        gasSwitches: dive.switches,
        tankPressures: dive.tankPressures,
        settings: const ScenarioSettings(),
        scenario: DiveScenario(
          id: 's',
          diveId: 'd',
          name: 'n',
          branchSeconds: branchSeconds,
          mode: ScenarioMode.replan,
          createdAt: DateTime(2026, 12, 12),
          updatedAt: DateTime(2026, 12, 12),
        ),
      ),
    );

    final branchRuntime = outcome.branch.runtimeSeconds;
    expect(branchRuntime % 60, isNot(0));
    final held = outcome.planOutcome!.stops.where((s) => !s.isGasSwitchOnly);
    expect(held, isNotEmpty);
    for (final stop in held) {
      expect(
        (branchRuntime + stop.arrivalRuntimeSeconds + stop.durationSeconds) %
            60,
        0,
        reason: 'the ${stop.depthMeters} m stop',
      );
    }
  });
}
