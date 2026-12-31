import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/gas_switch/gas_switch_efficiency.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_deco_status_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_analysis_retention.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_deco_sections.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_efficiency_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_toxicity_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

/// The Deco Status column's cards sit as far apart as the page's sections in
/// the layout the diver picked (issue #5242).
const _comp = TissueCompartment(
  compartmentNumber: 1,
  halfTimeN2: 4.0,
  halfTimeHe: 1.51,
  mValueAN2: 1.2599,
  mValueBN2: 0.5050,
  mValueAHe: 1.7424,
  mValueBHe: 0.4245,
);

const _status = DecoStatus(
  compartments: [_comp],
  ndlSeconds: 11022,
  ceilingMeters: 0.0,
  ttsSeconds: 120,
  gfLow: 0.5,
  gfHigh: 0.85,
  decoStops: [],
  currentDepthMeters: 10.0,
  ambientPressureBar: 2.0,
);

final _dive = Dive(
  id: 'dive-gap',
  dateTime: DateTime(2026, 11, 30, 9),
  profile: const [
    DiveProfilePoint(timestamp: 0, depth: 0),
    DiveProfilePoint(timestamp: 60, depth: 10),
  ],
);

final _analysis = ProfileAnalysis.empty().copyWith(
  decoStatuses: const [_status, _status],
  o2Exposure: const O2Exposure(
    cnsStart: 0,
    cnsEnd: 5,
    otu: 10,
    otuStart: 0,
    maxPpO2: 1.2,
    maxPpO2Depth: 10,
  ),
  gasSwitchEfficiency: const GasSwitchEfficiency(
    evaluated: true,
    windows: [],
    totalExtraDecoSeconds: 0,
  ),
);

Future<void> _pump(WidgetTester tester, DiveDetailLayout layout) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(AppSettings(diveDetailLayout: layout)),
        ),
        sourceProfileAnalysisProvider((
          diveId: _dive.id,
          sourceId: null,
        )).overrideWith((ref) async => _analysis),
        activeSourceProfileProvider(_dive.id).overrideWith((ref) => null),
        otuRunProvider(
          _dive.id,
        ).overrideWith((ref) async => const OtuRun.singleDay(0)),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: DiveDecoStatusSection(
                  dive: _dive,
                  retention: DiveDetailAnalysisRetention(),
                  stretch: false,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final layout in DiveDetailLayout.values) {
    testWidgets('the deco column keeps the ${layout.name} section gap', (
      tester,
    ) async {
      await _pump(tester, layout);

      final deco = tester.getRect(find.byType(CompactDecoStatusCard));
      final o2 = tester.getRect(find.byType(CompactO2ToxicityPanel));
      final switches = tester.getRect(find.byType(GasSwitchEfficiencyCard));
      expect(o2.top - deco.bottom, layout.sectionGap);
      expect(switches.top - o2.bottom, layout.sectionGap);
    });
  }
}
