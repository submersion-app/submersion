import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart_host.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_profile_overlay.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_profile_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_safety_summary_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_profile_strip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_strip_geometry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pinned_profile/pinned_strip_tooltip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visible_cursor_tooltip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// A 46-minute, 277-point dive, so the page is tall enough to scroll the
/// profile card away.
List<DiveProfilePoint> _profile(double maxDepth) => [
  for (var t = 0; t <= 46 * 60; t += 10)
    DiveProfilePoint(
      timestamp: t,
      depth: t < 150 ? t / 150 * maxDepth : (t > 2640 ? 0 : maxDepth - 3),
    ),
];

Dive _dive(String id, double maxDepth) =>
    createTestDiveWithBottomTime(id: id).copyWith(profile: _profile(maxDepth));

List<Override> _diveOverrides(Dive dive) => [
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
  tankPressuresProvider(
    dive.id,
  ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
  sourceProfileAnalysisProvider((diveId: dive.id, sourceId: null)).overrideWith(
    (ref) async => ProfileAnalysisService().analyze(
      diveId: dive.id,
      depths: [for (final p in dive.profile) p.depth],
      timestamps: [for (final p in dive.profile) p.timestamp],
    ),
  ),
];

void main() {
  final diveA = _dive('dive-a', 30);
  final diveB = _dive('dive-b', 18);

  Future<void> pumpPage(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
    ValueNotifier<String>? diveId,
    MockSettingsNotifier? notifier,
  }) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = await getBaseOverrides(
      settingsNotifier: notifier ?? MockSettingsNotifier(settings),
    );
    final original = FlutterError.onError;
    addTearDown(() => FlutterError.onError = original);
    FlutterError.onError = (d) {
      if (d.toString().contains('overflowed')) return;
      original?.call(d);
    };
    final id = diveId ?? ValueNotifier(diveA.id);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          ..._diveOverrides(diveA),
          ..._diveOverrides(diveB),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: id,
              builder: (context, value, _) =>
                  DiveDetailPage(diveId: value, embedded: true),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> scrollPastProfile(WidgetTester tester) async {
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
  }

  // Scrolling the card's top past the page's pins a live copy of the whole
  // card that squashes: its chart keeps its axes and lines as it shortens.
  testWidgets('the card pins and its chart squashes as it scrolls away', (
    tester,
  ) async {
    await pumpPage(tester);
    // The card in the page reports nothing: only the pinned copy does.
    final inPage = tester.widget<DiveProfileChartHost>(
      find.byType(DiveProfileChartHost),
    );
    expect(inPage.onPlotFrame, isNull);
    final cardTop = tester.getTopLeft(find.byType(DiveDetailProfileSection)).dy;
    final viewportTop = tester.getTopLeft(find.byType(Scrollable).first).dy;
    final restHeight = tester.getSize(find.byType(DiveProfileChart)).height;

    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(cardTop - viewportTop + 80);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }

    final copy = find.byWidgetPredicate(
      (w) => w is DiveDetailProfileSection && w.fillHeight,
    );
    expect(copy, findsOneWidget);
    final squashed = tester.getSize(
      find.descendant(of: copy, matching: find.byType(DiveProfileChart)),
    );
    // The chart takes its share of the 80 px, the slide the rest.
    expect(squashed.height, lessThan(restHeight - 1));
    expect(squashed.height, greaterThan(restHeight - 80));
    expect(
      tester
          .widget<DiveProfileChartHost>(
            find.descendant(
              of: copy,
              matching: find.byType(DiveProfileChartHost),
            ),
          )
          .onPlotFrame,
      isNotNull,
    );
  });

  // The strip covers the chart's plot before it has settled, and the chart's
  // own readout with it (issue #6322).
  testWidgets('one readout shows all through the hand-over, under a resting '
      'mouse', (tester) async {
    await pumpPage(tester);
    final scrollable = find.byType(Scrollable).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    final viewportTop = tester.getTopLeft(scrollable).dy;
    final cardTop =
        tester.getTopLeft(find.byType(DiveDetailProfileSection)).dy -
        viewportTop;
    Future<void> scrollTo(double pixels) async {
      position.jumpTo(pixels);
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    final plot = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is DiveDetailProfileSection && w.fillHeight,
      ),
      matching: find.byType(LineChart),
    );
    final strip = find.byType(PinnedProfileStrip);
    var scrolled = 0.0;
    while (strip.evaluate().isEmpty) {
      scrolled += 5;
      await scrollTo(cardTop + scrolled);
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final at =
        tester.getRect(strip).topCenter +
        Offset(0, tester.getSize(strip).height / 4);
    await mouse.moveTo(at);
    await tester.pump();
    await tester.pump();

    var byChart = 0;
    var byStrip = 0;
    while (strip.evaluate().isNotEmpty &&
        tester.widget<PinnedProfileStrip>(strip).condense < 1 &&
        tester.getRect(strip).contains(at)) {
      final chart = find.byType(VisibleCursorTooltip).evaluate().length;
      final own = find.byType(PinnedStripTooltip).evaluate().length;
      final opacity = tester
          .widget<PinnedProfileStrip>(strip)
          .backgroundOpacity;
      expect(chart + own, 1, reason: 'scrolled $scrolled, opacity $opacity');
      if (opacity >= 1) expect(own, 1, reason: 'scrolled $scrolled');
      byChart += chart;
      byStrip += own;
      scrolled += 5;
      await scrollTo(cardTop + scrolled);
    }
    expect(plot, findsOneWidget);
    expect(byChart, greaterThan(0));
    expect(byStrip, greaterThan(3));
  });

  testWidgets('no strip while the profile card is on screen', (tester) async {
    await pumpPage(tester);
    expect(find.byType(PinnedProfileOverlay), findsOneWidget);
    expect(find.byType(PinnedProfileStrip), findsNothing);
  });

  testWidgets('the strip appears after scrolling past the profile', (
    tester,
  ) async {
    await pumpPage(tester);
    await scrollPastProfile(tester);
    expect(find.byType(PinnedProfileStrip), findsOneWidget);
  });

  // The list's mini profile shows the cursor through the page, which must
  // keep bridging after the chart has scrolled away behind the strip.
  testWidgets('a scrub shows on the list with the card scrolled away '
      '(#5223)', (tester) async {
    await pumpPage(tester);
    await scrollPastProfile(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiveDetailPage)),
    );

    container.read(profileTrackingIndexProvider(diveA.id).notifier).state = 30;
    await tester.pump();
    expect(container.read(listProfileCursorProvider), (
      diveId: diveA.id,
      seconds: 300,
    ));
  });

  bool overlayEnabled(WidgetTester tester) => tester
      .widget<PinnedProfileOverlay>(find.byType(PinnedProfileOverlay))
      .enabled;

  testWidgets('no strip with the setting off', (tester) async {
    await pumpPage(
      tester,
      settings: const AppSettings(pinProfileOnScroll: false),
    );
    expect(overlayEnabled(tester), isFalse);
    await scrollPastProfile(tester);
    expect(find.byType(PinnedProfileStrip), findsNothing);
  });

  // The list layout folds every section to a row. A folded Profile row has
  // no card to pin, so nothing pins; an open one pins as the detailed
  // layout's card does (issue #5866).
  AppSettings listLayout({required bool profileOpen}) => AppSettings(
    diveDetailLayout: DiveDetailLayout.list,
    diveDetailSections: [
      for (final s in DiveDetailSectionConfig.defaultSections)
        // Every row open, so the page is tall enough to scroll the
        // profile away; only the Profile row's fold is under test.
        s.copyWith(
          expanded: s.id != DiveDetailSectionId.profile || profileOpen,
        ),
    ],
  );

  testWidgets('no strip in the list layout with the Profile row folded', (
    tester,
  ) async {
    await pumpPage(tester, settings: listLayout(profileOpen: false));
    expect(find.byType(DiveDetailProfileSection), findsNothing);
    await scrollPastProfile(tester);
    expect(find.byType(PinnedProfileStrip), findsNothing);
  });

  testWidgets('the strip pins in the list layout with the Profile row open '
      '(#5866)', (tester) async {
    await pumpPage(tester, settings: listLayout(profileOpen: true));
    expect(overlayEnabled(tester), isTrue);
    expect(find.byType(PinnedProfileStrip), findsNothing);
    await scrollPastProfile(tester);
    expect(find.byType(PinnedProfileStrip), findsOneWidget);
  });

  testWidgets('the open Profile row squashes as it pins in the list layout', (
    tester,
  ) async {
    await pumpPage(tester, settings: listLayout(profileOpen: true));
    final cardTop = tester.getTopLeft(find.byType(DiveDetailProfileSection)).dy;
    final viewportTop = tester.getTopLeft(find.byType(Scrollable).first).dy;
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(cardTop - viewportTop + 40);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(
      find.byWidgetPredicate(
        (w) => w is DiveDetailProfileSection && w.fillHeight,
      ),
      findsOneWidget,
    );
  });

  // The page keeps its place when the strip is turned on or off: the scroll
  // view is not rebuilt under a different parent (review M3).
  testWidgets('turning the setting off keeps the scroll position', (
    tester,
  ) async {
    final notifier = MockSettingsNotifier();
    await pumpPage(tester, notifier: notifier);
    final scrollable = find.byType(Scrollable).first;
    tester.state<ScrollableState>(scrollable).position.jumpTo(300);
    await tester.pump();

    await notifier.setPinProfileOnScroll(false);
    await tester.pump();
    await tester.pump();

    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      300,
    );
  });

  testWidgets('no strip when the profile section is hidden', (tester) async {
    await pumpPage(
      tester,
      settings: AppSettings(
        diveDetailSections: [
          for (final s in DiveDetailSectionConfig.defaultSections)
            s.id == DiveDetailSectionId.profile
                ? s.copyWith(visible: false)
                : s,
        ],
      ),
    );
    await scrollPastProfile(tester);
    expect(find.byType(PinnedProfileStrip), findsNothing);
  });

  testWidgets(
    'switching dives in the pane rebuilds the strip for the new dive',
    (tester) async {
      final id = ValueNotifier(diveA.id);
      await pumpPage(tester, diveId: id);
      await scrollPastProfile(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveDetailPage)),
      );
      container.read(profileTrackingIndexProvider(diveA.id).notifier).state =
          40;
      await tester.pump();

      id.value = diveB.id;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await scrollPastProfile(tester);

      final strip = tester.widget<PinnedProfileStrip>(
        find.byType(PinnedProfileStrip),
      );
      expect(strip.dive.id, diveB.id);
      expect(container.read(profileTrackingIndexProvider(diveB.id)), isNull);
    },
  );

  // The pinned copy starts at the zoom the reader left the card at, rather
  // than jumping out to the whole dive as it pins.
  testWidgets('the pinned copy starts at the card chart\'s zoom', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byTooltip('Zoom in').first);
    await tester.pump();
    final cardTop = tester.getTopLeft(find.byType(DiveDetailProfileSection)).dy;
    final viewportTop = tester.getTopLeft(find.byType(Scrollable).first).dy;
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(cardTop - viewportTop + 2);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    final copy = find.byWidgetPredicate(
      (w) => w is DiveDetailProfileSection && w.fillHeight,
    );
    final chart = tester.widget<DiveProfileChart>(
      find.descendant(of: copy, matching: find.byType(DiveProfileChart)),
    );
    expect(chart.viewport, isNotNull);
    expect(chart.viewport!.zoom, greaterThan(1.3));
  });

  // "Details" on a finding in the profile card scrolls to the safety review,
  // landing below the strip that pins on the way.
  testWidgets('a finding\'s Details lands the safety review below the strip', (
    tester,
  ) async {
    await pumpPage(tester);
    final host = tester.widget<DiveProfileChartHost>(
      find.byType(DiveProfileChartHost),
    );
    host.onSafetyFindingDetails!(
      SafetyFinding(
        id: 'f1',
        diveId: diveA.id,
        ruleId: SafetyRuleId.values.first,
        severity: SafetySeverity.values.first,
        engineVersion: 1,
        createdAt: DateTime(2026),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PinnedProfileStrip), findsOneWidget);
    final overlayTop = tester.getTopLeft(find.byType(PinnedProfileOverlay)).dy;
    final section = tester.getTopLeft(find.byType(DiveSafetySummarySection)).dy;
    expect(
      section - overlayTop,
      greaterThanOrEqualTo(kPinnedStripHeight - 0.5),
    );
  });
}
