import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/home_presets.dart';
import 'package:submersion/features/dashboard/presentation/panels/activity_calendar_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/coming_due_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/conditional_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/depth_mix_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/distribution_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/dives_per_month_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/first_dive_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/gear_service_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_profile_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_vs_average_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/next_trip_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/passport_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/ranking_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_outings_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_dives_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/sac_trend_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/species_seen_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/media_ribbon_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/dashboard_grid.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_row.dart';
import 'package:submersion/features/dashboard/presentation/widgets/quick_actions_card.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_entries.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/diver_passport/presentation/providers/diver_passport_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/home_species_banner.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_progress_card.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_new_media_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Home as a technical dashboard (issue #4824): the welcome banner and the
/// status lights, pinned above a grid of panels whose rows always run edge
/// to edge.
/// Which panels show, and in what order, comes from the diver's layout
/// (a preset they may have customised).
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = resolveHomeLayout(
      storedOrder: ref.watch(settingsProvider.select((s) => s.homePanelOrder)),
      storedHidden: ref.watch(
        settingsProvider.select((s) => s.hiddenHomePanels),
      ),
      legacyHiddenCards: ref.watch(
        settingsProvider.select((s) => s.hiddenHomeCards),
      ),
      quickActionsPlaced: ref.watch(
        settingsProvider.select((s) => s.homeQuickActionsPlaced),
      ),
    );
    final hiddenTiles = ref.watch(
      settingsProvider.select((s) => s.hiddenHomeKeyNumbers),
    );

    // A conditional panel joins the grid only once its data resolves to
    // something worth showing: loading and error both leave it out, so the
    // grid never lays out an empty box. A hidden panel's provider is never
    // watched (issue #4251): hiding a panel spares Home its work.
    bool show<T>(AsyncValue<T>? value, bool Function(T data) hasContent) =>
        value?.maybeWhen(data: hasContent, orElse: () => false) ?? false;
    AsyncValue<T>? watchIfShown<T>(
      HomePanelType panel,
      ProviderListenable<AsyncValue<T>> provider,
    ) => layout.hidden.contains(panel) ? null : ref.watch(provider);

    final media = watchIfShown(HomePanelType.photoRibbon, recentMediaProvider);
    final sites = watchIfShown(
      HomePanelType.recentSitesMap,
      recentSitesProvider,
    );
    final onThisDay = watchIfShown(HomePanelType.onThisDay, onThisDayProvider);
    final courses = watchIfShown(
      HomePanelType.activeCourses,
      activeCoursesProgressProvider,
    );
    final drafts = watchIfShown(
      HomePanelType.waitingForDownload,
      draftDivesProvider,
    );
    final species = watchIfShown(
      HomePanelType.speciesSeen,
      homeRecentSpeciesProvider,
    );
    final passport = watchIfShown(
      HomePanelType.passport,
      passportCertificationsProvider,
    );
    final gauges = ref.watch(dashboardGaugesProvider);
    final preDive =
        !layout.hidden.contains(HomePanelType.preDive) &&
        preDivePanelHasContent(ref);
    // Watched only when shown (issue #4251): the numbers read ten sources.
    final keyNumbers = layout.hidden.contains(HomePanelType.keyNumbers)
        ? null
        : ref.watch(homeKeyNumbersProvider).value;

    bool hasContent(HomePanelType panel) => switch (panel) {
      HomePanelType.photoRibbon => show(media, (m) => m.isNotEmpty),
      // Waits for the first photo result: photos arriving later would join
      // the map's row and change the panel the row is keyed by, which would
      // remount the map. A hidden photo panel never joins, so nothing waits.
      HomePanelType.recentSitesMap =>
        (media == null || media.hasValue || !media.isLoading) &&
            show(sites, (s) => s.isNotEmpty),
      HomePanelType.onThisDay => show(onThisDay, (d) => d.isNotEmpty),
      HomePanelType.activeCourses => show(courses, (c) => c.isNotEmpty),
      HomePanelType.waitingForDownload => show(
        drafts,
        (d) => draftsWaitingForDownload(d).isNotEmpty,
      ),
      HomePanelType.speciesSeen => show(species, (s) => s.isNotEmpty),
      HomePanelType.nextTrip => show(gauges, (g) => g.nextTrip != null),
      HomePanelType.preDive => preDive,
      HomePanelType.passport => show(passport, (p) => !p.isEmpty),
      // With every tile off, or none with anything to say yet, the row would
      // be an empty box.
      HomePanelType.keyNumbers =>
        KeyNumbersPanel.enabledTiles(hiddenTiles).isNotEmpty &&
            (keyNumbers == null ||
                KeyNumbersPanel.visibleTileCount(keyNumbers, hiddenTiles) > 0),
      _ => true,
    };

    final visible = [
      for (final p in layout.visible)
        if (hasContent(p)) p,
    ];
    final tier = homeWidthTierOf(context);
    final rows = packHomeRows(visible, tier);
    final noDives = ref.watch(diveStatisticsProvider).value?.totalDives == 0;
    // The status lights' row under the banner, left out when it would be
    // empty.
    final lights = homeHasLights(context, ref);

    double rowHeight(HomeRow row) =>
        row.panels.first == HomePanelType.keyNumbers
        ? KeyNumbersPanel.heightFor(
            context,
            tier,
            KeyNumbersPanel.visibleTileCount(keyNumbers, hiddenTiles),
          )
        : homePanelSpec(row.panels.first).growsWithContent
        ? double.infinity
        : homeRowHeight(row.height, context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The welcome banner and the lights stay above the scroll view,
            // so they hold their place while the panels scroll.
            const Padding(
              padding: EdgeInsets.fromLTRB(
                Spacing.s12,
                Spacing.s12,
                Spacing.s12,
                0,
              ),
              child: HeroHeader(),
            ),
            if (lights) const HomeLightsRow(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: AppHaptics.of(
                  context,
                ).refreshing(() async => _refresh(ref)),
                child: CustomScrollView(
                  slivers: [
                    // The gap under the pinned header. The lights' hit areas
                    // already leave most of it, so the full 12 would double
                    // it. Each card below brings the panels' own gap beneath
                    // it, so a card with nothing to show takes its gap with
                    // it and the panels always sit one panel gap under a card
                    // (issue #5405).
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: lights ? Spacing.s2 : Spacing.s12,
                      ),
                    ),
                    // Demo mode's way out heads the page (issue #4436).
                    const SliverToBoxAdapter(
                      child: DemoModeDashboardCard(margin: _cardMargin),
                    ),
                    // The species model offer, for a diver who would
                    // otherwise never hear of it (issue #4881). A banner,
                    // so it runs edge to edge; only its gap is the page's.
                    const SliverToBoxAdapter(
                      child: HomeSpeciesBanner(
                        margin: EdgeInsets.only(bottom: DashboardGrid.gap),
                      ),
                    ),
                    // New photos and videos not yet checked for species
                    // (issue #5127): an offer, never a run of its own.
                    const SliverToBoxAdapter(
                      child: SpeciesNewMediaCard(margin: _cardMargin),
                    ),
                    // Find species over many dives, while it runs (issue
                    // #5127): draws nothing otherwise.
                    const SliverToBoxAdapter(
                      child: SpeciesBatchProgressCard(margin: _cardMargin),
                    ),
                    SliverPadding(
                      // Keep home-indicator clearance inside the scrolling
                      // content without shortening the viewport.
                      padding: EdgeInsets.fromLTRB(
                        Spacing.s12,
                        0,
                        Spacing.s12,
                        Spacing.s12 + MediaQuery.paddingOf(context).bottom,
                      ),
                      // The first-dive panel cannot be hidden, so an empty
                      // log keeps the grid even with every panel off. With
                      // dives, no panel to show (all off, or the ones on
                      // have nothing today) points at the settings.
                      sliver: visible.isEmpty && !noDives
                          ? const SliverToBoxAdapter(child: _AllHiddenState())
                          : DashboardGrid(
                              rows: rows,
                              panelBuilder: _panel,
                              rowHeight: rowHeight,
                              leadingFirst:
                                  rows.isEmpty ||
                                  rows.first.panels.first !=
                                      HomePanelType.keyNumbers,
                              // A row like the others, so it closes up
                              // under its buttons (issue #5818).
                              leading: noDives
                                  ? HomePanelRow(
                                      flexes: const [1],
                                      gap: 0,
                                      maxHeight: homeRowHeight(
                                        HomePanelHeight.medium,
                                        context,
                                      ),
                                      children: const [FirstDivePanel()],
                                    )
                                  : null,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A card above the panels: the panels' 12-point gutters, and the gap
  /// between the panels below it, so it sits as close to them as they sit to
  /// each other (issue #5405).
  static const _cardMargin = EdgeInsets.fromLTRB(
    Spacing.s12,
    0,
    Spacing.s12,
    DashboardGrid.gap,
  );

  static Widget _panel(HomePanelType panel) => switch (panel) {
    HomePanelType.keyNumbers => const KeyNumbersPanel(),
    HomePanelType.quickActions => const QuickActionsCard(),
    HomePanelType.waitingForDownload => const WaitingForDownloadPanel(),
    HomePanelType.preDive => const PreDivePanel(),
    HomePanelType.activeCourses => const ActiveCoursePanel(),
    HomePanelType.activityCalendar => const ActivityCalendarPanel(),
    HomePanelType.recentOutings => const RecentOutingsPanel(),
    HomePanelType.gearService => const GearServicePanel(),
    HomePanelType.comingDue => const ComingDuePanel(),
    HomePanelType.nextTrip => const NextTripPanel(),
    HomePanelType.latestProfile => const LatestProfilePanel(),
    HomePanelType.latestVsAverage => const LatestVsAveragePanel(),
    HomePanelType.recentDives => const RecentDivesPanel(),
    HomePanelType.sacTrend => const SacTrendPanel(),
    HomePanelType.depthMix => const DepthMixPanel(),
    HomePanelType.divesPerMonth => const DivesPerMonthPanel(),
    HomePanelType.gasMix => const GasMixPanel(),
    HomePanelType.diveTypes => const DiveTypesPanel(),
    HomePanelType.topSites => const TopSitesPanel(),
    HomePanelType.topBuddies => const TopBuddiesPanel(),
    HomePanelType.speciesSeen => const SpeciesSeenPanel(),
    HomePanelType.photoRibbon => const PhotosPanel(),
    HomePanelType.recentSitesMap => const RecentSitesPanel(),
    HomePanelType.onThisDay => const OnThisDayPanel(),
    HomePanelType.passport => const PassportPanel(),
  };

  /// Everything Home reads, so a pull to refresh reloads all of it.
  void _refresh(WidgetRef ref) {
    ref.invalidate(diveStatisticsProvider);
    // The welcome banner's totals and countries.
    ref.invalidate(careerTotalsProvider);
    ref.invalidate(logbookDiveCountsProvider);
    ref.invalidate(homeCountriesVisitedProvider);
    ref.invalidate(recentDivesProvider);
    ref.invalidate(dashboardGaugesProvider);
    ref.invalidate(daysSinceLastDiveProvider);
    ref.invalidate(homeSpeciesCountProvider);
    ref.invalidate(yearInReviewProvider);
    ref.invalidate(recentMediaProvider);
    ref.invalidate(onThisDayProvider);
    ref.invalidate(recentSitesProvider);
    ref.invalidate(certificationListNotifierProvider);
    // What the passport panel reads.
    ref.invalidate(certificationMetadataProvider);
    // The service clocks derive from this; invalidating the base forces a
    // fresh evaluation of every clock.
    ref.invalidate(activeEquipmentClocksProvider);
    ref.invalidate(activeCoursesProgressProvider);
    ref.invalidate(draftDivesProvider);
    ref.invalidate(homeTripChecklistProvider);
    ref.invalidate(homeActivityDaysProvider);
    ref.invalidate(homeMonthlyDivesProvider);
    ref.invalidate(homeSacSeriesProvider);
    ref.invalidate(homeRecentRuntimesProvider);
    ref.invalidate(homeRecentDepthsProvider);
    ref.invalidate(homeRecentDaysProvider);
    ref.invalidate(homeAveragesProvider);
    ref.invalidate(homeGasMixProvider);
    ref.invalidate(homeDiveTypesProvider);
    ref.invalidate(homeTopBuddiesProvider);
    ref.invalidate(homeRecentSpeciesProvider);
    ref.invalidate(homeLatestDiveProvider);
    // Reads the documents itself, so it is not reached through the gauges.
    ref.invalidate(homeComingDueProvider);
    ref.invalidate(homeNewSpeciesThisYearProvider);
    ref.invalidate(homeDeepestThisYearProvider);
    ref.invalidate(homeKeyNumbersProvider);
  }
}

/// Shown when the diver has switched every panel off: points at the
/// settings page where they come back, instead of leaving a blank page.
class _AllHiddenState extends StatelessWidget {
  const _AllHiddenState();

  /// Above and below the message: far enough down that it sits in the
  /// page's open space rather than tucked under the header.
  static const double _inset = 96;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: _inset),
      child: Column(
        children: [
          Text(
            l10n.dashboard_allHidden_message,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Spacing.s16),
          FilledButton.tonal(
            onPressed: () => context.push('/settings/appearance/home'),
            child: Text(l10n.dashboard_allHidden_customize),
          ),
        ],
      ),
    );
  }
}
