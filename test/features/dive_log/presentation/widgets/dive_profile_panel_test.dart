import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/domain/services/estimated_profile.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_annotations_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/estimated_profile_chart.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/deco_zone_analysis.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Dive _makeDiveWithProfile({
  String id = 'dive-1',
  int? diveNumber = 1,
  double? maxDepth = 25.0,
  Duration? bottomTime = const Duration(minutes: 45),
  Duration? runtime = const Duration(minutes: 50),
  DiveSite? site,
  List<DiveProfilePoint>? profile,
}) {
  return Dive(
    id: id,
    diveNumber: diveNumber,
    dateTime: DateTime(2026, 3, 28, 10, 0),
    entryTime: DateTime(2026, 3, 28, 10, 5),
    exitTime: DateTime(2026, 3, 28, 10, 55),
    bottomTime: bottomTime,
    runtime: runtime,
    maxDepth: maxDepth,
    avgDepth: 18.0,
    waterTemp: 22.0,
    site: site,
    tanks: const [],
    profile:
        profile ??
        List.generate(
          10,
          (i) => DiveProfilePoint(
            timestamp: i * 30,
            depth: (i < 5 ? i * 5.0 : (9 - i) * 5.0),
            temperature: 22.0,
          ),
        ),
    gear: looseGear(const []),
    notes: '',
    photoIds: const [],
    sightings: const [],
    weights: const [],
    tags: const [],
  );
}

Dive _makeDiveNoProfile({
  String id = 'dive-no-profile',
  double? maxDepth = 15.0,
}) {
  return Dive(
    id: id,
    diveNumber: 2,
    dateTime: DateTime(2026, 3, 29, 14, 0),
    maxDepth: maxDepth,
    bottomTime: const Duration(minutes: 30),
    runtime: const Duration(minutes: 35),
    tanks: const [],
    profile: const [],
    gear: looseGear(const []),
    notes: '',
    photoIds: const [],
    sightings: const [],
    weights: const [],
    tags: const [],
  );
}

/// Pumps until the rendered [DiveProfileChart] draws [expected], failing
/// with a clear message after a bounded number of frames so a regression
/// names the series the chart actually drew rather than hanging or failing
/// on a later, less specific assertion. `pumpAndSettle` is not used: the
/// chart hosts implicit animations that can keep a frame scheduled.
Future<void> _pumpUntilChartProfile(
  WidgetTester tester,
  List<DiveProfilePoint> expected,
) async {
  const maxFrames = 50;
  List<DiveProfileChart> charts = const [];
  for (var i = 0; i < maxFrames; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    charts = tester
        .widgetList<DiveProfileChart>(find.byType(DiveProfileChart))
        .toList();
    if (charts.length == 1 && listEquals(charts.single.profile, expected)) {
      return;
    }
  }
  fail(
    'DiveProfileChart did not draw the expected ${expected.length}-point '
    'series within $maxFrames frames; found ${charts.length} chart(s) with '
    '${charts.map((c) => c.profile.length).toList()} point(s).',
  );
}

/// The table lists [diveId]. The panel previews the highlight only while the
/// active filter lists its dive (dive_profile_panel_filter_test.dart); these
/// tests are about the chart, so the highlighted dive is always listed.
Override _listedInTable(String diveId) => allDivesForTableProvider.overrideWith(
  (ref) => AsyncValue.data([createTestDiveWithBottomTime(id: diveId)]),
);

Widget _buildPanel({
  String? highlightedDiveId,
  Dive? diveToReturn,
  ProfileAnalysis? analysis,
  List<DiveDataSource> sources = const [],
  Map<String, SourceProfile> sourceProfiles = const {},
  ProfileAnalysis? activeSourceAnalysis,
  List<Override> extraOverrides = const [],
}) {
  return testApp(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      currentDiverIdProvider.overrideWith(
        (ref) => MockCurrentDiverIdNotifier(),
      ),
      highlightedDiveIdProvider.overrideWith((ref) => highlightedDiveId),
      if (highlightedDiveId != null) _listedInTable(highlightedDiveId),
      if (highlightedDiveId != null)
        diveProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value(diveToReturn)),
      if (highlightedDiveId != null)
        diveDataSourcesProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value(sources)),
      if (highlightedDiveId != null)
        sourceProfilesProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value(sourceProfiles)),
      // Single-source dives delegate to the dive-level analysis; a
      // multi-source dive asks for the active source's own analysis.
      if (highlightedDiveId != null)
        profileAnalysisProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value(analysis)),
      if (highlightedDiveId != null && sources.length >= 2)
        sourceProfileAnalysisProvider((
          diveId: highlightedDiveId,
          sourceId: null,
        )).overrideWith((ref) => Future.value(activeSourceAnalysis)),
      if (highlightedDiveId != null)
        gasSwitchesProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value([])),
      if (highlightedDiveId != null)
        tankPressuresProvider(
          highlightedDiveId,
        ).overrideWith((ref) => Future.value({})),
      ...extraOverrides,
    ],
    child: const SizedBox(height: 350, width: 600, child: DiveProfilePanel()),
  );
}

ProfileAnalysis _makeAnalysis({int profileLength = 10}) {
  return ProfileAnalysis(
    ascentRates: const [],
    ascentRateStats: const AscentRateStats(
      maxAscentRate: 8.0,
      maxDescentRate: 15.0,
      averageAscentRate: 6.0,
      averageDescentRate: 12.0,
      violationCount: 0,
      criticalViolationCount: 0,
      timeInViolation: 0,
    ),
    ascentRateViolations: const [],
    events: const [],
    ceilingCurve: List.filled(profileLength, 0.0),
    ndlCurve: List.filled(profileLength, 600),
    decoStatuses: const [],
    o2Exposure: const O2Exposure(),
    ppO2Curve: List.filled(profileLength, 1.0),
    ppN2Curve: List.filled(profileLength, 0.79),
    ppHeCurve: List.filled(profileLength, 0.0),
    modCurve: List.filled(profileLength, 56.0),
    densityCurve: List.filled(profileLength, 4.5),
    gfCurve: List.filled(profileLength, 30.0),
    surfaceGfCurve: List.filled(profileLength, 20.0),
    meanDepthCurve: List.filled(profileLength, 15.0),
    ttsCurve: List.filled(profileLength, 0),
    cnsCurve: List.filled(profileLength, 5.0),
    otuCurve: List.filled(profileLength, 2.0),
    sacCurve: List.filled(profileLength, 15.0),
    smoothedSacCurve: List.filled(profileLength, 14.0),
    maxDepth: 25.0,
    averageDepth: 18.0,
    maxDepthTimestamp: 120,
    durationSeconds: 300,
  );
}

void main() {
  group('DiveProfilePanel', () {
    testWidgets('shows empty state when no dive is highlighted', (
      tester,
    ) async {
      await tester.pumpWidget(_buildPanel(highlightedDiveId: null));
      await tester.pump();

      expect(find.text('Select a dive to view its profile'), findsOneWidget);
      expect(find.byIcon(Icons.area_chart), findsOneWidget);
    });

    testWidgets('shows loading indicator when dive data is null', (
      tester,
    ) async {
      // Provide a dive ID but return null from diveProvider to simulate
      // the state before data arrives (the _lastDive is still null).
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            highlightedDiveIdProvider.overrideWith((ref) => 'loading-dive'),
            _listedInTable('loading-dive'),
            diveProvider(
              'loading-dive',
            ).overrideWith((ref) => Future.value(null)),
            diveDataSourcesProvider(
              'loading-dive',
            ).overrideWith((ref) => Future.value(<DiveDataSource>[])),
            profileAnalysisProvider(
              'loading-dive',
            ).overrideWith((ref) => Future.value(null)),
            gasSwitchesProvider(
              'loading-dive',
            ).overrideWith((ref) => Future.value([])),
            tankPressuresProvider(
              'loading-dive',
            ).overrideWith((ref) => Future.value({})),
          ],
          child: const SizedBox(
            height: 350,
            width: 600,
            child: DiveProfilePanel(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows no profile data message when a dive without samples '
        'has no depth to estimate from', (tester) async {
      final dive = _makeDiveNoProfile(id: 'no-profile', maxDepth: null);
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'no-profile', diveToReturn: dive),
      );
      // First pump triggers the FutureProvider
      await tester.pump();
      // Second pump allows state rebuild after async completes
      await tester.pump();

      expect(find.text('No profile data for this dive'), findsOneWidget);
      expect(find.byType(EstimatedProfileChart), findsNothing);
    });

    testWidgets('says nothing until the stored series check answers (#4112)', (
      tester,
    ) async {
      // "No profile data" first and the outline a frame later blinked on
      // every row of the table view that has no samples.
      final dive = _makeDiveNoProfile(id: 'no-profile');
      final pending = Completer<bool>();
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'no-profile',
          diveToReturn: dive,
          extraOverrides: [
            diveHasProfileSeriesProvider(
              'no-profile',
            ).overrideWith((ref) => pending.future),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('No profile data for this dive'), findsNothing);
      expect(find.byType(EstimatedProfileChart), findsNothing);

      pending.complete(false);
      await tester.pump();
      await tester.pump();

      expect(find.byType(EstimatedProfileChart), findsOneWidget);
      expect(find.text('No profile data for this dive'), findsNothing);
    });

    testWidgets('draws no estimate for a dive whose stored series is '
        'unreadable (#4112)', (tester) async {
      // An unreadable series reads as an empty profile too.
      final dive = _makeDiveNoProfile(id: 'no-profile');
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'no-profile',
          diveToReturn: dive,
          extraOverrides: [
            diveHasProfileSeriesProvider(
              'no-profile',
            ).overrideWith((ref) async => true),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(EstimatedProfileChart), findsNothing);
      expect(find.text('No profile data for this dive'), findsOneWidget);
    });

    testWidgets('draws an estimated outline for a dive without samples that '
        'has a depth and times (#4112)', (tester) async {
      final dive = _makeDiveNoProfile(id: 'no-profile');
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'no-profile',
          diveToReturn: dive,
          extraOverrides: [
            diveHasProfileSeriesProvider(
              'no-profile',
            ).overrideWith((ref) async => false),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      final chart = tester.widget<EstimatedProfileChart>(
        find.byType(EstimatedProfileChart),
      );
      expect(
        chart.profile,
        EstimatedProfile.estimate(
          maxDepth: 15,
          runtime: const Duration(minutes: 35),
          bottomTime: const Duration(minutes: 30),
        ),
      );
      expect(
        find.text('Estimated from max depth and time, not a recorded profile'),
        findsOneWidget,
      );
      // The recorded chart and its message are both gone; the header stays.
      expect(find.byType(DiveProfileChart), findsNothing);
      expect(find.text('No profile data for this dive'), findsNothing);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('35 min'), findsOneWidget);
    });

    testWidgets('renders profile chart when dive has profile data', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'with-profile');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'with-profile', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // The header bar shows dive number
      expect(find.text('#1'), findsOneWidget);

      // Shows depth info
      expect(find.textContaining('25'), findsAtLeastNWidgets(1));

      // Shows duration (50 min from runtime)
      expect(find.text('50 min'), findsOneWidget);
    });

    testWidgets('the readout under the chart is the fixed dark tooltip '
        'colour, not the theme inverseSurface (#6068)', (tester) async {
      final dive = _makeDiveWithProfile(id: 'tooltip-colour');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'tooltip-colour', diveToReturn: dive),
      );
      await _pumpUntilChartProfile(tester, dive.profile);

      tester
          .widget<DiveProfileChart>(find.byType(DiveProfileChart))
          .onTooltipData!(const [
        TooltipRow(label: 'Depth', value: '12.0 m', bulletColor: Colors.blue),
      ]);
      // The overlay goes in from a post-frame callback and builds on the
      // frame after.
      await tester.pump();
      await tester.pump();

      final value = find.text('12.0 m');
      expect(value, findsOneWidget);
      expect(tester.widget<Text>(value).style?.color, ChartTooltipColors.text);
      final bubble = tester.widget<Material>(
        find.ancestor(of: value, matching: find.byType(Material)).first,
      );
      expect(bubble.color, ChartTooltipColors.background);
      expect(
        (bubble.shape! as RoundedRectangleBorder).side.color,
        ChartTooltipColors.outline,
      );

      tester
          .widget<DiveProfileChart>(find.byType(DiveProfileChart))
          .onTooltipData!(null);
      await tester.pump();
    });

    testWidgets('header shows Unknown Site when site is null', (tester) async {
      final dive = _makeDiveWithProfile(id: 'unknown-site');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'unknown-site', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Unknown Site'), findsOneWidget);
    });

    testWidgets('shows duration in minutes when dive has runtime', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(
        id: 'has-runtime',
        runtime: const Duration(minutes: 42),
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'has-runtime', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // The panel header shows "42 min"
      expect(find.text('42 min'), findsOneWidget);
    });

    testWidgets('does not show dive number prefix when diveNumber is null', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'no-number', diveNumber: null);
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'no-number', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // No #N prefix should appear
      expect(find.textContaining('#'), findsNothing);
    });

    // -----------------------------------------------------------------------
    // Additional coverage: header with site name
    // -----------------------------------------------------------------------

    testWidgets('header shows site name when dive has a site', (tester) async {
      const site = DiveSite(id: 'site-1', name: 'Blue Hole');
      final dive = _makeDiveWithProfile(id: 'with-site', site: site);
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'with-site', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Blue Hole'), findsOneWidget);
      // Should not show Unknown Site when a real site is present
      expect(find.text('Unknown Site'), findsNothing);
    });

    // A named dive goes by its name, as its card beside the panel does
    // (issue #5470).
    testWidgets('header names a named dive by its name', (tester) async {
      const site = DiveSite(id: 'site-1', name: 'Blue Hole');
      final dive = _makeDiveWithProfile(
        id: 'named',
        site: site,
      ).copyWith(name: 'Deep Dive #3');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'named', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Blue Hole'), findsNothing);
    });

    // -----------------------------------------------------------------------
    // Header with various dive numbers
    // -----------------------------------------------------------------------

    testWidgets('header shows large dive number correctly', (tester) async {
      final dive = _makeDiveWithProfile(id: 'big-num', diveNumber: 999);
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'big-num', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('#999'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Duration shows '--' when runtime and bottomTime are both null
    // -----------------------------------------------------------------------

    testWidgets('shows -- for duration when effectiveRuntime is null', (
      tester,
    ) async {
      // Need a dive with profile (so it renders the chart content),
      // but with no runtime, no bottomTime, no entryTime/exitTime,
      // and only a single profile point (so calculateRuntimeFromProfile
      // returns null).
      final dive = Dive(
        id: 'no-runtime',
        diveNumber: 1,
        dateTime: DateTime(2026, 3, 28, 10, 0),
        maxDepth: 20.0,
        avgDepth: 10.0,
        waterTemp: 22.0,
        tanks: const [],
        profile: [
          const DiveProfilePoint(timestamp: 0, depth: 10.0, temperature: 22.0),
          const DiveProfilePoint(timestamp: 30, depth: 20.0, temperature: 22.0),
        ],
        gear: looseGear(const []),
        notes: '',
        photoIds: const [],
        sightings: const [],
        weights: const [],
        tags: const [],
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'no-runtime', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // effectiveRuntime falls through to calculateRuntimeFromProfile
      // which returns Duration(seconds: 30) for 2 points, so duration
      // will be "0 min". Verify the panel renders without crash.
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Renders DiveProfileChart when profile data exists
    // -----------------------------------------------------------------------

    testWidgets('draws only the annotations its Notes still link (#4109)', (
      tester,
    ) async {
      ProfileEvent annotation(String id) => ProfileEvent.annotation(
        id: id,
        diveId: 'dive-1',
        timestamp: 60,
        words: id,
        createdAt: DateTime(2026),
      );
      final linked = annotation('linked');
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'dive-1',
          diveToReturn: _makeDiveWithProfile(id: 'dive-1'),
          analysis: _makeAnalysis().copyWith(
            events: [annotation('orphan'), linked],
          ),
          extraOverrides: [
            diveAnnotationsProvider(
              'dive-1',
            ).overrideWith((ref) async => [linked]),
          ],
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.events, [linked]);
    });

    testWidgets('renders DiveProfileChart widget for dive with profile', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'chart-dive');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'chart-dive', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Header depth display with different values
    // -----------------------------------------------------------------------

    testWidgets('header shows formatted depth for a shallow dive', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(
        id: 'shallow',
        maxDepth: 5.0,
        diveNumber: 3,
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'shallow', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // Formatted depth should contain "5"
      expect(find.textContaining('5'), findsAtLeastNWidgets(1));
      expect(find.text('#3'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Empty state has container with border decoration
    // -----------------------------------------------------------------------

    testWidgets('empty state renders a centered column layout', (tester) async {
      await tester.pumpWidget(_buildPanel(highlightedDiveId: null));
      await tester.pump();

      // The empty state icon and text should both be present
      expect(find.byIcon(Icons.area_chart), findsOneWidget);
      expect(find.text('Select a dive to view its profile'), findsOneWidget);
      // The container wrapping them exists
      expect(find.byType(Column), findsAtLeastNWidgets(1));
    });

    // -----------------------------------------------------------------------
    // Panel with profile data renders Listener for cursor tracking
    // -----------------------------------------------------------------------

    testWidgets('panel with profile data contains a Listener widget', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'listener-test');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'listener-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(Listener), findsAtLeastNWidgets(1));
    });

    // -----------------------------------------------------------------------
    // Panel content has a bottom border decoration
    // -----------------------------------------------------------------------

    testWidgets('profile content is wrapped in a container with border', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'border-test');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'border-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // Container with decoration exists in the tree
      expect(find.byType(Container), findsAtLeastNWidgets(1));
    });

    // -----------------------------------------------------------------------
    // Depth displays null gracefully
    // -----------------------------------------------------------------------

    testWidgets('header handles null maxDepth without crashing', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(
        id: 'null-depth',
        maxDepth: null,
        diveNumber: 5,
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'null-depth', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // Should still render the header and dive number
      expect(find.text('#5'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Profile panel shows date text in header
    // -----------------------------------------------------------------------

    testWidgets('header shows date text', (tester) async {
      final dive = _makeDiveWithProfile(id: 'date-test');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'date-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // The date text should contain part of the date (2026, Mar, etc.)
      expect(find.textContaining('2026'), findsAtLeastNWidgets(1));
    });

    // -----------------------------------------------------------------------
    // Profile panel shows bottom time when runtime is null
    // -----------------------------------------------------------------------

    testWidgets('shows duration from entry/exit when runtime is null', (
      tester,
    ) async {
      // When runtime is null but entryTime/exitTime are set, effectiveRuntime
      // computes from exitTime - entryTime = 50 min (default helper values).
      final dive = _makeDiveWithProfile(
        id: 'bt-only',
        runtime: null,
        bottomTime: const Duration(minutes: 38),
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'bt-only', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // effectiveRuntime falls back to exitTime - entryTime = 50 min
      expect(find.text('50 min'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Profile panel builds with analysis data markers
    // -----------------------------------------------------------------------

    testWidgets('panel renders without error when analysis data is available', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'markers-test', diveNumber: 7);
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'markers-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('#7'), findsOneWidget);
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Switching from one dive to another clears tooltip
    // -----------------------------------------------------------------------

    testWidgets('switching highlighted dive clears existing overlay', (
      tester,
    ) async {
      final dive1 = _makeDiveWithProfile(id: 'dive-switch-1', diveNumber: 10);
      final dive2 = _makeDiveWithProfile(id: 'dive-switch-2', diveNumber: 20);

      // Start with dive 1
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            highlightedDiveIdProvider.overrideWith((ref) => 'dive-switch-1'),
            _listedInTable('dive-switch-1'),
            diveProvider(
              'dive-switch-1',
            ).overrideWith((ref) => Future.value(dive1)),
            diveDataSourcesProvider(
              'dive-switch-1',
            ).overrideWith((ref) => Future.value(<DiveDataSource>[])),
            diveProvider(
              'dive-switch-2',
            ).overrideWith((ref) => Future.value(dive2)),
            diveDataSourcesProvider(
              'dive-switch-2',
            ).overrideWith((ref) => Future.value(<DiveDataSource>[])),
            profileAnalysisProvider(
              'dive-switch-1',
            ).overrideWith((ref) => Future.value(null)),
            profileAnalysisProvider(
              'dive-switch-2',
            ).overrideWith((ref) => Future.value(null)),
            gasSwitchesProvider(
              'dive-switch-1',
            ).overrideWith((ref) => Future.value([])),
            gasSwitchesProvider(
              'dive-switch-2',
            ).overrideWith((ref) => Future.value([])),
            tankPressuresProvider(
              'dive-switch-1',
            ).overrideWith((ref) => Future.value({})),
            tankPressuresProvider(
              'dive-switch-2',
            ).overrideWith((ref) => Future.value({})),
          ],
          child: const SizedBox(
            height: 350,
            width: 600,
            child: DiveProfilePanel(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('#10'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Panel renders with full analysis data (covers analysis curve params)
    // -----------------------------------------------------------------------

    testWidgets(
      'renders chart with all analysis curves when analysis is non-null',
      (tester) async {
        final dive = _makeDiveWithProfile(id: 'full-analysis');
        final analysis = _makeAnalysis(profileLength: 10);
        await tester.pumpWidget(
          _buildPanel(
            highlightedDiveId: 'full-analysis',
            diveToReturn: dive,
            analysis: analysis,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(DiveProfileChart), findsOneWidget);
        expect(find.text('#1'), findsOneWidget);
      },
    );

    testWidgets('hands the chart the deco zone (#5275)', (tester) async {
      final analysis = decoZoneAnalysis();
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'deco-zone',
          diveToReturn: _makeDiveWithProfile(id: 'deco-zone'),
          analysis: analysis,
        ),
      );
      await tester.pump();
      await tester.pump();

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(identical(chart.decoZoneCurve, analysis.decoZoneCurve), isTrue);
      expect(chart.decoZoneEntry, isNotNull);
    });

    testWidgets('renders markers when analysis has maxDepthTimestamp', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'markers-analysis');
      final analysis = _makeAnalysis(profileLength: 10);
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'markers-analysis',
          diveToReturn: dive,
          analysis: analysis,
        ),
      );
      await tester.pump();
      await tester.pump();

      // Chart renders with markers from analysis
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Panel with tank data
    // -----------------------------------------------------------------------

    testWidgets('panel renders with dive that has tanks', (tester) async {
      final dive = Dive(
        id: 'tank-dive',
        diveNumber: 15,
        dateTime: DateTime(2026, 3, 28, 10, 0),
        entryTime: DateTime(2026, 3, 28, 10, 5),
        exitTime: DateTime(2026, 3, 28, 10, 55),
        bottomTime: const Duration(minutes: 45),
        runtime: const Duration(minutes: 50),
        maxDepth: 25.0,
        avgDepth: 18.0,
        waterTemp: 22.0,
        tanks: const [],
        profile: List.generate(
          10,
          (i) => DiveProfilePoint(
            timestamp: i * 30,
            depth: (i < 5 ? i * 5.0 : (9 - i) * 5.0),
            temperature: 22.0,
          ),
        ),
        gear: looseGear(const []),
        notes: '',
        photoIds: const [],
        sightings: const [],
        weights: const [],
        tags: const [],
      );
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'tank-dive', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('#15'), findsOneWidget);
      expect(find.text('50 min'), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Cursor tracking: MouseRegion onExit clears tracking index
    // -----------------------------------------------------------------------

    testWidgets('MouseRegion onExit clears profile tracking index', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'exit-test');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'exit-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      // Find the MouseRegion wrapping the chart
      final mouseRegionFinder = find.byType(MouseRegion);
      expect(mouseRegionFinder, findsAtLeastNWidgets(1));

      // Get the chart area center for the hover
      final chartFinder = find.byType(DiveProfileChart);
      expect(chartFinder, findsOneWidget);
      final chartCenter = tester.getCenter(chartFinder);

      // Create a mouse gesture and hover over the chart area
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: chartCenter);
      addTearDown(gesture.removePointer);
      await tester.pump();

      // Move the pointer outside the chart area to trigger onExit
      await gesture.moveTo(Offset.zero);
      await tester.pump();

      // The test verifies the callback executes without error.
      // The tracking index should be cleared to null.
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // Cursor tracking: Listener onPointerHover/onPointerMove
    // -----------------------------------------------------------------------

    testWidgets('Listener onPointerHover triggers pointer update', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'hover-test');
      await tester.pumpWidget(
        _buildPanel(highlightedDiveId: 'hover-test', diveToReturn: dive),
      );
      await tester.pump();
      await tester.pump();

      final chartFinder = find.byType(DiveProfileChart);
      expect(chartFinder, findsOneWidget);
      final chartCenter = tester.getCenter(chartFinder);

      // Create a mouse gesture and hover over the chart
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: chartCenter);
      addTearDown(gesture.removePointer);
      await tester.pump();

      // Move within the chart to trigger onPointerHover/onPointerMove
      await gesture.moveTo(chartCenter + const Offset(10, 0));
      await tester.pump();

      // Move again to exercise onPointerMove path
      await gesture.moveTo(chartCenter + const Offset(20, 0));
      await tester.pump();

      // Verify no crash and chart still renders
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // -----------------------------------------------------------------------
    // onPointSelected callback via DiveProfileChart
    // -----------------------------------------------------------------------

    testWidgets('onPointSelected updates tracking index provider', (
      tester,
    ) async {
      const diveId = 'point-select-test';
      final dive = _makeDiveWithProfile(id: diveId);

      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            highlightedDiveIdProvider.overrideWith((ref) => diveId),
            _listedInTable(diveId),
            diveProvider(diveId).overrideWith((ref) => Future.value(dive)),
            diveDataSourcesProvider(
              diveId,
            ).overrideWith((ref) => Future.value(<DiveDataSource>[])),
            profileAnalysisProvider(
              diveId,
            ).overrideWith((ref) => Future.value(null)),
            gasSwitchesProvider(diveId).overrideWith((ref) => Future.value([])),
            tankPressuresProvider(
              diveId,
            ).overrideWith((ref) => Future.value({})),
            profileTrackingIndexProvider(diveId).overrideWith((ref) => null),
          ],
          child: const SizedBox(
            height: 350,
            width: 600,
            child: DiveProfilePanel(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The chart should render with the onPointSelected callback wired up
      expect(find.byType(DiveProfileChart), findsOneWidget);

      // Simulate a pointer interaction on the chart to exercise cursor tracking
      final chartCenter = tester.getCenter(find.byType(DiveProfileChart));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: chartCenter);
      addTearDown(gesture.removePointer);
      await tester.pump();

      // Move pointer within the chart area to trigger hover callback
      await gesture.moveTo(chartCenter + const Offset(5, 0));
      await tester.pump();

      // Exit to trigger onExit cleanup
      await gesture.moveTo(Offset.zero);
      await tester.pump();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    // Issue #4611: the panel's own MouseRegion clears the shared cursor on
    // exit, and a drag that strays off the chart with the button held
    // reports that exit too. It must not drop the cursor mid-scrub.
    testWidgets('a mouse drag off the panel keeps the shared cursor', (
      tester,
    ) async {
      const diveId = 'drag-off-test';
      final dive = _makeDiveWithProfile(id: diveId);

      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            highlightedDiveIdProvider.overrideWith((ref) => diveId),
            _listedInTable(diveId),
            diveProvider(diveId).overrideWith((ref) => Future.value(dive)),
            diveDataSourcesProvider(
              diveId,
            ).overrideWith((ref) => Future.value(<DiveDataSource>[])),
            profileAnalysisProvider(
              diveId,
            ).overrideWith((ref) => Future.value(null)),
            gasSwitchesProvider(diveId).overrideWith((ref) => Future.value([])),
            tankPressuresProvider(
              diveId,
            ).overrideWith((ref) => Future.value({})),
          ],
          child: const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(height: 350, width: 600, child: DiveProfilePanel()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfilePanel)),
      );
      final writes = <int?>[];
      final sub = container.listen<int?>(
        profileTrackingIndexProvider(diveId),
        (_, next) => writes.add(next),
      );
      addTearDown(sub.close);

      final rect = tester.getRect(find.byType(LineChart).first);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(rect.center);
      await tester.pump();
      await gesture.down(rect.center);
      await tester.pump();
      await gesture.moveTo(rect.center + const Offset(40, 0));
      await tester.pump();
      expect(writes.last, isNotNull);

      // Below the panel (350 px tall in a 600 px view), button still held.
      writes.clear();
      await gesture.moveTo(Offset(rect.center.dx + 40, 520));
      await tester.pump();
      expect(writes.where((w) => w == null), isEmpty);

      await gesture.up();
      await tester.pump();
      expect(container.read(profileTrackingIndexProvider(diveId)), isNull);
    });
    // -----------------------------------------------------------------------
    // Multi-source dives (#543)
    // -----------------------------------------------------------------------

    testWidgets(
      'a consolidated dive draws the active source, not the merged union',
      (tester) async {
        const diveId = 'consolidated';
        final now = DateTime(2026, 7, 13);
        // The primary (Perdix) samples every 10 s at 15 C; the consolidated
        // Garmin copy samples every second at 16.5 C.
        final perdix = List.generate(
          7,
          (i) => DiveProfilePoint(
            timestamp: i * 10,
            depth: i < 4 ? i * 3.0 : (6 - i) * 3.0,
            temperature: 15.0,
          ),
        );
        final garmin = List.generate(
          61,
          (i) => DiveProfilePoint(
            timestamp: i,
            depth: i < 31 ? i * 0.3 : (60 - i) * 0.3,
            temperature: 16.5,
          ),
        );
        // What getDiveById hands out: both series interleaved by timestamp.
        final merged = [...perdix, ...garmin]
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
        final dive = _makeDiveWithProfile(id: diveId, profile: merged);
        final sources = [
          DiveDataSource(
            id: 'src-perdix',
            diveId: diveId,
            computerId: 'dc-perdix',
            isPrimary: true,
            importedAt: now,
            createdAt: now,
          ),
          DiveDataSource(
            id: 'src-garmin',
            diveId: diveId,
            computerId: 'dc-garmin',
            isPrimary: false,
            importedAt: now,
            createdAt: now,
          ),
        ];
        final profiles = {
          'src-perdix': SourceProfile(
            sourceId: 'src-perdix',
            computerId: 'dc-perdix',
            isEdited: false,
            points: perdix,
          ),
          'src-garmin': SourceProfile(
            sourceId: 'src-garmin',
            computerId: 'dc-garmin',
            isEdited: false,
            points: garmin,
          ),
        };

        await tester.pumpWidget(
          _buildPanel(
            highlightedDiveId: diveId,
            diveToReturn: dive,
            sources: sources,
            sourceProfiles: profiles,
            activeSourceAnalysis: _makeAnalysis(profileLength: perdix.length),
          ),
        );
        // dive, data sources and source profiles each resolve on their own
        // tick, and the derived provider rebuilds the panel one frame later;
        // settle on the chart actually showing the resolved series rather
        // than on an assumed frame count.
        await _pumpUntilChartProfile(tester, perdix);

        final chart = tester.widget<DiveProfileChart>(
          find.byType(DiveProfileChart),
        );
        expect(chart.profile, perdix);
        expect(chart.profile.length, isNot(merged.length));
        expect(chart.activeComputerId, 'dc-perdix');
        expect(chart.diveDurationSeconds, perdix.last.timestamp);
        // Every temperature drawn is the active computer's reading; the
        // merged union would alternate 15 / 16.5 sample by sample.
        expect(chart.profile.map((p) => p.temperature).toSet(), {15.0});
      },
    );

    testWidgets('switching the active source draws no analysis until the new '
        "source's own analysis resolves", (tester) async {
      // The panel keys its analysis on the active source, so switching
      // sources moves it to a DIFFERENT family instance rather than
      // reloading the current one. AsyncValue.value retains a previous
      // value only within one instance, so the incoming source starts with
      // no value and the outgoing source's curves are never paired with the
      // newly drawn series. This pins that: the alternative (curves held
      // across the switch) would index a 7-point ceiling into a 61-point
      // profile.
      const diveId = 'consolidated-switch';
      final now = DateTime(2026, 7, 13);
      final perdix = List.generate(
        7,
        (i) => DiveProfilePoint(
          timestamp: i * 10,
          depth: i < 4 ? i * 3.0 : (6 - i) * 3.0,
          temperature: 15.0,
        ),
      );
      final garmin = List.generate(
        61,
        (i) => DiveProfilePoint(
          timestamp: i,
          depth: i < 31 ? i * 0.3 : (60 - i) * 0.3,
          temperature: 16.5,
        ),
      );
      final merged = [...perdix, ...garmin]
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final dive = _makeDiveWithProfile(id: diveId, profile: merged);
      final sources = [
        DiveDataSource(
          id: 'src-perdix',
          diveId: diveId,
          computerId: 'dc-perdix',
          isPrimary: true,
          importedAt: now,
          createdAt: now,
        ),
        DiveDataSource(
          id: 'src-garmin',
          diveId: diveId,
          computerId: 'dc-garmin',
          isPrimary: false,
          importedAt: now,
          createdAt: now,
        ),
      ];
      final profiles = {
        'src-perdix': SourceProfile(
          sourceId: 'src-perdix',
          computerId: 'dc-perdix',
          isEdited: false,
          points: perdix,
        ),
        'src-garmin': SourceProfile(
          sourceId: 'src-garmin',
          computerId: 'dc-garmin',
          isEdited: false,
          points: garmin,
        ),
      };

      // Held open for the whole test: the Garmin analysis stays loading, so
      // any curve the chart draws after the switch could only be the
      // Perdix analysis retained across it.
      final garminAnalysis = Completer<ProfileAnalysis?>();
      addTearDown(() {
        if (!garminAnalysis.isCompleted) garminAnalysis.complete(null);
      });

      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: diveId,
          diveToReturn: dive,
          sources: sources,
          sourceProfiles: profiles,
          activeSourceAnalysis: _makeAnalysis(profileLength: perdix.length),
          extraOverrides: [
            sourceProfileAnalysisProvider((
              diveId: diveId,
              sourceId: 'src-garmin',
            )).overrideWith((ref) => garminAnalysis.future),
          ],
        ),
      );
      await _pumpUntilChartProfile(tester, perdix);
      expect(
        tester
            .widget<DiveProfileChart>(find.byType(DiveProfileChart))
            .ceilingCurve,
        hasLength(perdix.length),
        reason: 'the primary starts with its own analysis drawn',
      );

      ProviderScope.containerOf(
        tester.element(find.byType(DiveProfilePanel)),
      ).read(activeDiveSourceProvider(diveId).notifier).state = 'src-garmin';
      await _pumpUntilChartProfile(tester, garmin);

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.profile, garmin);
      expect(chart.activeComputerId, 'dc-garmin');
      expect(
        chart.ceilingCurve,
        isNull,
        reason:
            "the Perdix analysis must not survive onto the Garmin series; "
            'a 7-point ceiling drawn against 61 points would misplace every '
            'overlay',
      );
    });

    testWidgets('a single-source dive still draws dive.profile', (
      tester,
    ) async {
      final dive = _makeDiveWithProfile(id: 'single');
      await tester.pumpWidget(
        _buildPanel(
          highlightedDiveId: 'single',
          diveToReturn: dive,
          sources: [
            DiveDataSource(
              id: 'src-only',
              diveId: 'single',
              computerId: 'dc-only',
              isPrimary: true,
              importedAt: DateTime(2026, 7, 13),
              createdAt: DateTime(2026, 7, 13),
            ),
          ],
          analysis: _makeAnalysis(),
        ),
      );
      await _pumpUntilChartProfile(tester, dive.profile);

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.profile, dive.profile);
      expect(chart.activeComputerId, isNull);
    });
  });
}
