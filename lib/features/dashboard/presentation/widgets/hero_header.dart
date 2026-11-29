import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_quick_actions_and_lights.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_diver_avatar.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/about_submersion.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// The row inside Home's hero band, the original banner's height: the
/// + quick actions menu, the status lights, the career totals, the diver
/// switcher and the app logo, which opens About Submersion. No greeting: the
/// band is for what the diver acts on. The band draws the ocean behind it.
///
/// From 800 points wide everything sits on one line, with the quiet totals
/// (dives, hours, sites, countries) between the lights and the logo. On a
/// phone the totals line sits over the + menu and the lights' short form.
///
/// Dive and time totals come from [careerTotalsProvider], so they include the
/// diver's pre-app logbook and agree with the Insights overview (issue #808).
class HeroHeader extends ConsumerWidget {
  const HeroHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);
    return Padding(
      // Tightest on the right so the logo sits close to the band's edge.
      padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 8, 4),
      child: isDesktop ? _wide(context, ref) : _phone(context, ref),
    );
  }

  Widget _wide(BuildContext context, WidgetRef ref) => Row(
    children: [
      const HomeQuickActionsMenu(onOcean: true),
      const SizedBox(width: 4),
      Expanded(flex: 3, child: homeWideLights(context, ref, onOcean: true)),
      const SizedBox(width: 16),
      // Takes its share of the row so the logo always closes it; the totals
      // sit centred in it and scale down rather than overflow.
      const Expanded(flex: 2, child: Center(child: _QuietStats())),
      // The diver's full name, just left of the logo. Collapses when there
      // is no diver to show; brings its own gap otherwise.
      const HeroDiverAvatar(showName: true),
      const SizedBox(width: 8),
      const _AboutLogo(size: _AboutLogo.wideSize),
    ],
  );

  Widget _phone(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium?.copyWith(
      color: Colors.white,
      fontWeight: FontWeight.w600,
    );
    Text line(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final totals = ref
        .watch(careerTotalsProvider)
        // A reload (pull to refresh) keeps the last totals on screen rather
        // than flashing the loading line.
        .when(
          skipLoadingOnReload: true,
          data: (career) => line(
            career.combinedDives == 0
                ? _noDivesHeadline(context, ref)
                : context.l10n.dashboard_hero_phoneTotals(
                    career.combinedDives,
                    // Whole hours counted down, as the Key numbers tile
                    // counts them, so one screen never shows two totals.
                    formatHomeHours(career.combinedTimeSeconds),
                  ),
          ),
          loading: () => line(context.l10n.dashboard_hero_loading),
          error: (_, _) => line(context.l10n.dashboard_hero_error),
        );
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: totals,
              ),
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    const HomeQuickActionsMenu(onOcean: true),
                    Expanded(
                      child: HomeLightsScroller(
                        children: homePhoneLightChips(
                          context,
                          ref,
                          onOcean: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // The avatar alone, just left of the logo.
        const HeroDiverAvatar(),
        const SizedBox(width: 4),
        const _AboutLogo(size: _AboutLogo.phoneSize),
      ],
    );
  }

  /// A career of zero is not an empty logbook when every dive is excluded, so
  /// the first-dive prompt waits for the logbook counts.
  String _noDivesHeadline(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ref
        .watch(logbookDiveCountsProvider)
        .when(
          loading: () => l10n.dashboard_hero_loading,
          error: (_, _) => l10n.dashboard_hero_error,
          data: (counts) => counts.allExcluded
              ? l10n.insights_empty_allExcluded_title
              : l10n.dashboard_hero_noDives,
        );
  }
}

/// Subdued lifetime stats for the band on wide screens: regular weight,
/// reduced opacity and hairline dividers, so they are present but never
/// louder than the status lights beside them.
class _QuietStats extends ConsumerWidget {
  const _QuietStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `value`, not the `valueOrNull` polyfill: a pull to refresh reloads the
    // dive statistics these totals depend on, and the polyfill reads null
    // for that reload, which would blank the stats until it lands.
    final career = ref.watch(careerTotalsProvider).value;
    if (career == null || career.combinedDives == 0) {
      return const SizedBox.shrink();
    }
    // Sites stay logged-only: the prior-experience offset records dives and
    // time, not the distinct sites behind them.
    final totalSites = ref.watch(diveStatisticsProvider).value?.totalSites;
    final countries = ref.watch(homeCountriesVisitedProvider).value ?? 0;
    final hours = formatHomeHours(career.combinedTimeSeconds);

    final items = <(String, String)>[
      ('${career.combinedDives}', context.l10n.dashboard_hero_statDives),
      (hours, context.l10n.dashboard_hero_statHours),
      if (totalSites != null)
        ('$totalSites', context.l10n.dashboard_hero_statSites),
      if (countries > 0)
        ('$countries', context.l10n.dashboard_hero_statCountries),
    ];

    final theme = Theme.of(context);
    // FittedBox: at mid desktop widths the stat columns can exceed their
    // share of the row; scale down rather than overflow it.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 32,
                margin: const EdgeInsets.symmetric(horizontal: 20),
                color: Colors.white.withValues(alpha: 0.15),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  items[i].$1,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  items[i].$2.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.55),
                    letterSpacing: 1.2,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The app icon closing the band: opens About Submersion, as Settings'
/// About section does. One button node, named by its tooltip, with a tap
/// target no smaller than the icon ([wideSize] or [phoneSize]).
class _AboutLogo extends StatelessWidget {
  final double size;

  const _AboutLogo({required this.size});

  static const double wideSize = 52;
  static const double phoneSize = 44;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.settings_about_aboutSubmersion,
      onPressed: () => showAboutSubmersion(context),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Image.asset('assets/icon/icon.png', width: size, height: size),
    );
  }
}
