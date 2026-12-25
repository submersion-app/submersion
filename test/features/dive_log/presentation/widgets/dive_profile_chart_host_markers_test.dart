import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_profile_chart_scope.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart_host.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The max depth and pressure threshold markers stay on offer on a chart
/// that picks presets (issue #5504): their switches live in the chart
/// state, so one switched off on the chart must still be there to switch
/// back on.
void main() {
  const profile = [
    DiveProfilePoint(timestamp: 0, depth: 0),
    DiveProfilePoint(timestamp: 60, depth: 18),
    DiveProfilePoint(timestamp: 120, depth: 20),
    DiveProfilePoint(timestamp: 180, depth: 0),
  ];

  Future<void> pumpHost(
    WidgetTester tester, {
    List<Override> scoped = const [],
  }) async {
    final dive = createTestDiveWithBottomTime().copyWith(profile: profile);
    final base = await getBaseOverrides();
    final host = SizedBox(
      width: 800,
      height: 500,
      child: DiveProfileChartHost(dive: dive),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveProvider(dive.id).overrideWith((ref) async => dive),
          diveDataSourcesProvider(
            dive.id,
          ).overrideWith((ref) async => <DiveDataSource>[]),
          sourceProfilesProvider(
            dive.id,
          ).overrideWith((ref) async => <String, SourceProfile>{}),
          gasSwitchesProvider(
            dive.id,
          ).overrideWith((ref) async => <GasSwitchWithTank>[]),
          sourceProfileAnalysisProvider((
            diveId: dive.id,
            sourceId: null,
          )).overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: scoped.isEmpty
                ? host
                : ProviderScope(overrides: scoped, child: host),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  DiveProfileChart chart(WidgetTester tester) =>
      tester.widget<DiveProfileChart>(find.byType(DiveProfileChart));

  ProfileLegend legend(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(DiveProfileChart)),
  ).read(profileLegendProvider.notifier);

  testWidgets('the markers are on offer on the dive page', (tester) async {
    await pumpHost(tester);

    expect(chart(tester).showMaxDepthMarker, isTrue);
    expect(chart(tester).showPressureThresholdMarkers, isTrue);
  });

  testWidgets('a marker switched off on the chart stays on offer', (
    tester,
  ) async {
    await pumpHost(tester);

    legend(tester)
      ..toggleMaxDepthMarker()
      ..togglePressureMarkers();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Still handed to the chart, which draws them or not by its own state.
    expect(chart(tester).showMaxDepthMarker, isTrue);
    expect(chart(tester).showPressureThresholdMarkers, isTrue);
  });

  testWidgets('Home, which keeps its own lines, offers neither', (
    tester,
  ) async {
    await pumpHost(tester, scoped: latestProfileChartOverrides);

    expect(chart(tester).showMaxDepthMarker, isFalse);
    expect(chart(tester).showPressureThresholdMarkers, isFalse);
  });
}
