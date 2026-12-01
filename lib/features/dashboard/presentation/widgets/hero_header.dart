import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/theme/spacing.dart';

import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_diver_avatar.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_search_button.dart';
import 'package:submersion/features/insights/domain/career_totals.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/about_submersion.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Home's welcome banner (issue #5003): a personalized greeting, key stats,
/// and animated ambient ocean effects (caustic shimmer + rising bubbles).
/// Shown when the diver picks the Banner header in Settings > Home.
///
/// At desktop widths (>=800) subdued lifetime stats fill the center; on
/// phones the banner keeps the compact greeting + headline stats layout.
/// The app logo closes the banner and opens About Submersion.
///
/// Dive and time totals come from [careerTotalsProvider], so they include the
/// diver's pre-app logbook and agree with the Insights overview (issue #808).
class HeroHeader extends ConsumerWidget {
  const HeroHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diverAsync = ref.watch(dashboardDiverProvider);
    final careerAsync = ref.watch(careerTotalsProvider);
    final theme = Theme.of(context);
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);

    return Semantics(
      label: context.l10n.dashboard_semantics_greetingBanner,
      child: OceanBackground(
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          // Compact insets; tightest on the right so the logo sits close
          // to the banner edge.
          padding: const EdgeInsets.fromLTRB(
            _leadingInset,
            _verticalInset,
            Spacing.s12,
            _verticalInset,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // A wide desktop banner has room for the search pill by the
              // logo; a narrower one puts a search icon in its place.
              final pill =
                  isDesktop && constraints.maxWidth >= _searchPillRowWidth;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Collapses only when there is no diver to show; brings its own
                  // gap otherwise.
                  const HeroDiverAvatar(),
                  _greetingSlot(
                    pill: pill,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Greeting. A reload (a diver switch) keeps the last
                        // name, as the avatar beside it keeps the last diver.
                        diverAsync.when(
                          skipLoadingOnReload: true,
                          data: (diver) {
                            final greeting = _getGreeting(context);
                            final name =
                                diver?.name.split(' ').first ??
                                context.l10n.dashboard_hero_diverFallbackName;
                            return Text(
                              context.l10n.dashboard_greeting_withName(
                                greeting,
                                name,
                              ),
                              // Two lines at most: the banner stays pinned, so
                              // a long name at a large text size must not push
                              // the panels off the screen.
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            );
                          },
                          loading: () => Text(
                            context.l10n.dashboard_greeting_withoutName(
                              _getGreeting(context),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          error: (_, _) => Text(
                            context.l10n.dashboard_greeting_withoutName(
                              _getGreeting(context),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        // Desktop shows the greeting alone; the quiet center
                        // stats carry the numbers.
                        if (!isDesktop) ...[
                          const SizedBox(height: 4),
                          // Headline stats (phone)
                          // A reload (pull to refresh) keeps the last totals
                          // on screen rather than flashing the loading line.
                          careerAsync.when(
                            skipLoadingOnReload: true,
                            data: (career) {
                              final screenWidth = MediaQuery.sizeOf(
                                context,
                              ).width;
                              final isNarrow = screenWidth < 600;
                              return Text(
                                career.combinedDives == 0
                                    ? _noDivesHeadline(context, ref)
                                    : _buildHeadlineStats(
                                        context,
                                        career,
                                        isNarrow: isNarrow,
                                      ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              );
                            },
                            loading: () => Text(
                              context.l10n.dashboard_hero_loading,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: Colors.white.withValues(alpha: 0.9),
                              ),
                            ),
                            error: (_, _) => Text(
                              context.l10n.dashboard_hero_error,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: Colors.white.withValues(alpha: 0.9),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Search sits right of the stats, by the logo, at every
                  // desktop width (issue #5258): the pill where there is
                  // room, else the icon.
                  if (pill) ...[
                    const SizedBox(width: 24),
                    // Their own width, up to the cap; past it they scale down.
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: _statsMaxWidth,
                      ),
                      child: const _QuietStats(),
                    ),
                    const SizedBox(width: 24),
                    // What the greeting and the stats leave, so no ocean is
                    // left empty beside them.
                    const Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: HeroSearchButton(),
                      ),
                    ),
                  ] else if (isDesktop) ...[
                    const SizedBox(width: 24),
                    const Expanded(flex: 2, child: _QuietStats()),
                    const SizedBox(width: 12),
                    const HeroSearchButton(compact: true),
                  ],
                  const SizedBox(width: 16),
                  const _AboutLogo(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The inset before the avatar, wider than the right one, which is kept
  /// tightest so the logo sits close to the banner edge.
  static const double _leadingInset = 18;

  /// Above and below the content. The banner stays pinned above the panels,
  /// so every point here comes out of their room; kept just clear of the
  /// logo and the text (issue #5243).
  static const double _verticalInset = 10;

  /// The banner row's width from which the search pill shows. Desktop
  /// windows open 1280 wide, and with the sidebar extended Home's banner row
  /// is about 1035 of that, so the pill shows at startup. Below this the
  /// stats keep the room and a search icon sits by the logo.
  static const double _searchPillRowWidth = 960;

  /// The widest the stats take beside the pill: four of them at text scale
  /// 1, in Roboto. With the greeting's 320 cap, the avatar, the logo and the
  /// gaps, the row's fixed parts stay under [_searchPillRowWidth], so the
  /// pill's slot can shrink but the row cannot overflow.
  static const double _statsMaxWidth = 420;

  /// The greeting's place in the row: its own width, up to 320 points, when
  /// the search pill shares the row, so the pill takes the room the
  /// greeting does not need; otherwise the room left beside the stats.
  static Widget _greetingSlot({required bool pill, required Widget child}) =>
      pill
      ? ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: child,
        )
      : Expanded(child: child);

  String _getGreeting(BuildContext context) {
    final hour = clock.now().hour;
    if (hour < 12) return context.l10n.dashboard_greeting_morning;
    if (hour < 17) return context.l10n.dashboard_greeting_afternoon;
    return context.l10n.dashboard_greeting_evening;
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

  String _buildHeadlineStats(
    BuildContext context,
    CareerTotals career, {
    bool isNarrow = false,
  }) {
    final dives = career.combinedDives;

    final parts = <String>[];

    // "N dives logged" would misdescribe a total that includes the diver's
    // prior offset: those dives are precisely the ones NOT logged in-app, and
    // the Insights breakdown reserves "logged" for the in-app count. Divers
    // without prior experience keep the original copy.
    final String diveText;
    if (career.hasPriorDives) {
      diveText = dives == 1
          ? context.l10n.dashboard_hero_divesTotalOne
          : context.l10n.dashboard_hero_divesTotalOther(dives);
    } else {
      diveText = dives == 1
          ? context.l10n.dashboard_hero_divesLoggedOne
          : context.l10n.dashboard_hero_divesLoggedOther(dives);
    }
    parts.add(diveText);

    final totalTimeSeconds = career.combinedTimeSeconds;
    final hours = totalTimeSeconds / 3600;
    if (hours >= 1) {
      // As the Key numbers tile counts them, so banner mode never shows two
      // different totals on one screen.
      parts.add(
        context.l10n.dashboard_hero_hoursUnderwater(
          formatHomeHours(totalTimeSeconds),
        ),
      );
    } else if (totalTimeSeconds > 0) {
      final minutes = totalTimeSeconds ~/ 60;
      parts.add(context.l10n.dashboard_hero_minutesUnderwater(minutes));
    }

    return parts.join(isNarrow ? '\n' : ' • ');
  }
}

/// Subdued lifetime stats for the desktop hero: regular weight, reduced
/// opacity and hairline dividers, so they are present but never louder than
/// the greeting.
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
    // FittedBox: at mid desktop widths the five stat columns can exceed
    // the space between greeting and banner edge; scale down rather than
    // overflow the row.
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

/// The app icon closing the banner: opens About Submersion, as the compact
/// bar's logo does. One button node, named by its tooltip, with a tap target
/// no smaller than the icon.
class _AboutLogo extends StatelessWidget {
  const _AboutLogo();

  /// At the usual text size this sets the desktop banner's height (with the
  /// vertical insets), since the greeting there is one line; a larger text
  /// size or a wrapped greeting grows the banner past it (issue #5243).
  static const double _size = 56;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.settings_about_aboutSubmersion,
      onPressed: () => showAboutSubmersion(context),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Image.asset('assets/icon/icon.png', width: _size, height: _size),
    );
  }
}
