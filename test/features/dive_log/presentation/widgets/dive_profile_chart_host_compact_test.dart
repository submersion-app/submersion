import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_range_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart_host.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The compact host is the Home preview (issue #5401): no legend row, no
/// zoom buttons and no safety findings lane, since none of them can be used
/// on a chart that only opens the dive when tapped.
void main() {
  const profile = [
    DiveProfilePoint(timestamp: 0, depth: 0),
    DiveProfilePoint(timestamp: 60, depth: 18),
    DiveProfilePoint(timestamp: 120, depth: 20),
    DiveProfilePoint(timestamp: 180, depth: 0),
  ];

  Future<DiveProfileChart> pumpHost(
    WidgetTester tester, {
    bool? compact,
    List<Override> extra = const [],
  }) async {
    final dive = createTestDiveWithBottomTime().copyWith(profile: profile);
    final base = await getBaseOverrides();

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
          ...extra,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 500,
              child: compact == null
                  ? DiveProfileChartHost(dive: dive)
                  : DiveProfileChartHost(dive: dive, compact: compact),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    return tester.widget<DiveProfileChart>(find.byType(DiveProfileChart));
  }

  testWidgets('compact hides the legend, zoom controls and findings lane', (
    tester,
  ) async {
    final chart = await pumpHost(tester, compact: true);

    expect(chart.showLegend, isFalse);
    expect(chart.showZoomControls, isFalse);
    expect(chart.safetyFindings, isNull);
  });

  testWidgets('the host keeps its legend and zoom controls by default', (
    tester,
  ) async {
    final chart = await pumpHost(tester);

    expect(chart.showLegend, isTrue);
    expect(chart.showZoomControls, isTrue);
  });

  // The dive page's cursor, range and selections outlive it (none of their
  // providers auto-dispose), so the Home preview must not draw them: it has no
  // way to clear them.
  testWidgets('compact ignores the dive page\'s cursor and range', (
    tester,
  ) async {
    final dive = createTestDiveWithBottomTime();
    var reviewReads = 0;
    final chart = await pumpHost(
      tester,
      compact: true,
      extra: [
        profileTrackingIndexProvider(dive.id).overrideWith((ref) => 2),
        rangeSelectionProvider(dive.id).overrideWith(
          (ref) => RangeSelectionNotifier()
            ..initialize(180)
            ..toggleRangeMode(),
        ),
        safetyReviewProvider(dive.id).overrideWith((ref) async {
          reviewReads++;
          return null;
        }),
      ],
    );

    expect(chart.highlightedTimestamp, isNull);
    expect(chart.rangeSelection, isNull);
    expect(chart.highlightRange, isNull);
    expect(chart.speciesHighlight, isNull);
    // Its findings are never drawn, so the review never runs for Home.
    expect(reviewReads, 0);
  });

  testWidgets('the full host still draws the dive page\'s cursor', (
    tester,
  ) async {
    final dive = createTestDiveWithBottomTime();
    final chart = await pumpHost(
      tester,
      extra: [profileTrackingIndexProvider(dive.id).overrideWith((ref) => 2)],
    );

    expect(chart.highlightedTimestamp, 120);
  });
}
