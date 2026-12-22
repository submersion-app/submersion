import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_settings.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_draft_provider.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_request_inputs_provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

import '../../../dive_log/domain/services/safety_review_fixtures.dart';

void main() {
  // A computer that logs an NDL but no stops (#5288) must not turn the deco
  // stops into bottom time: the lab would open on the 9 m stop.
  test('the lab opens at the end of the bottom time when the deco stop source '
      'is a computer that recorded no stops', () async {
    final shape = buildProfile([
      (45.0, 150),
      (45.0, 2400),
      (9.0, 240),
      (9.0, 300),
      (6.0, 30),
      (6.0, 600),
      (3.0, 30),
      (3.0, 900),
      (0.0, 60),
    ]);
    final profile = [
      for (var i = 0; i < shape.depths.length; i++)
        DiveProfilePoint(
          timestamp: shape.timestamps[i],
          depth: shape.depths[i],
          ndl: shape.timestamps[i] < 300 ? 600 : null,
        ),
    ];
    final calculated = ProfileAnalysisService(
      gfLow: 0.3,
      gfHigh: 0.7,
    ).analyze(diveId: 'd', depths: shape.depths, timestamps: shape.timestamps);
    final (analysis, _) = overlayComputerDecoData(
      calculated,
      profile,
      decoStopSource: MetricDataSource.computer,
    );
    final container = ProviderContainer(
      overrides: [
        labRequestInputsProvider('d').overrideWith(
          (ref) async => LabRequestInputs(
            dive: Dive(id: 'd', dateTime: DateTime(2026), profile: profile),
            profile: profile,
            depths: shape.depths,
            timestamps: shape.timestamps,
            diveMode: DiveMode.oc,
            tanks: const [],
            gasSwitches: const [],
            tankPressures: const {},
            startCns: 0,
            startOtu: 0,
            settings: const ScenarioSettings(),
          ),
        ),
        profileAnalysisProvider('d').overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);

    final branch = await container.read(labDefaultBranchProvider('d').future);

    expect(analysis.decoStopCurve, everyElement(0.0));
    expect(shape.depths[shape.timestamps.indexOf(branch)], 45.0);
  });
}
