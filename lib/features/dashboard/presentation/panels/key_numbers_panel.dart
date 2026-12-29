import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_tile_charts.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const double _gap = 8;

/// The row of headline numbers at the top of Home: up to eight tiles, each
/// its own filled box and tap target, sharing the rows they wrap into.
class KeyNumbersPanel extends ConsumerWidget {
  const KeyNumbersPanel({super.key});

  /// Tiles in a row: all on desktop; on a tablet all up to four, otherwise
  /// half (rounded up) so the rows come out even; two on a phone.
  static int tilesPerRow(HomeWidthTier tier, int tileCount) => switch (tier) {
    HomeWidthTier.desktop => tileCount < 1 ? 1 : tileCount,
    HomeWidthTier.tablet => tileCount <= 4 ? tileCount : (tileCount + 1) ~/ 2,
    HomeWidthTier.phone => 2,
  };

  /// The tiles this diver has on, from their hidden set (null: the default).
  static Set<HomeKeyNumber> enabledTiles(Set<String>? hidden) {
    final off = hidden ?? defaultHiddenKeyNumbers.map((t) => t.name).toSet();
    return {
      for (final t in HomeKeyNumber.values)
        if (!off.contains(t.name)) t,
    };
  }

  /// How many tiles show: enabled and with something to say. While the
  /// numbers load every enabled tile holds a placeholder.
  static int visibleTileCount(HomeKeyNumbers? numbers, Set<String>? hidden) {
    final enabled = enabledTiles(hidden);
    if (numbers == null) return enabled.length;
    return enabled.where(numbers.has).length;
  }

  /// Whether the first tile takes a row of its own as a headline: on a
  /// phone, where tiles pair up, an odd count would otherwise leave the last
  /// tile alone on a half-empty row.
  static bool headlineFirst(HomeWidthTier tier, int tileCount) =>
      tier == HomeWidthTier.phone && tileCount.isOdd;

  /// The height of a row of tiles: its title, number and comparison line at
  /// the diver's text size, and no more, so no tile keeps an empty band under
  /// its text (issue #6165). Whole pixels, and never past a short row, whose
  /// growth with the text is capped.
  static double _rowHeight(BuildContext context, {required bool headline}) {
    final theme = Theme.of(context);
    final text =
        homeTextLineHeight(context, _valueStyle(theme, headline: headline)) +
        homeTextLineHeight(context, theme.textTheme.labelSmall);
    return math.min(
      HomePanel.heightAround(context, text).ceilToDouble(),
      homeRowHeight(HomePanelHeight.short, context),
    );
  }

  /// The panel's height for [tileCount] tiles at [tier]: a row sized to its
  /// text per line of tiles.
  static double heightFor(
    BuildContext context,
    HomeWidthTier tier,
    int tileCount,
  ) {
    final count = tileCount < 1 ? 1 : tileCount;
    final perRow = tilesPerRow(tier, count);
    final headline = headlineFirst(tier, count);
    final plainRows = headline
        ? (count - 1) ~/ perRow
        : (count + perRow - 1) ~/ perRow;
    return plainRows * (_rowHeight(context, headline: false) + _gap) -
        _gap +
        (headline ? _rowHeight(context, headline: true) + _gap : 0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(
      settingsProvider.select((s) => s.hiddenHomeKeyNumbers),
    );
    final numbers = ref.watch(homeKeyNumbersProvider);
    final enabled = enabledTiles(hidden);
    final tier = homeWidthTierOf(context);

    final List<_Tile> tiles;
    final n = numbers.value;
    if (n == null) {
      tiles = [
        for (final _ in enabled)
          _Tile(
            title: '',
            // A tile still loading belongs to no area yet.
            icon: Icons.more_horiz,
            accentKey: HomeAccentKeys.dashboard,
            value: '',
            unit: '',
            semantics: '',
            child: numbers.hasError
                ? Text(context.l10n.dashboard_panel_loadError)
                : const SizedBox(),
          ),
      ];
    } else {
      final shown = [
        for (final t in HomeKeyNumber.values)
          if (enabled.contains(t) && n.has(t)) t,
      ];
      final headline = headlineFirst(tier, shown.length);
      final now = clock.now();
      tiles = [
        for (var i = 0; i < shown.length; i++)
          headline && i == 0
              ? _tileFor(context, ref, shown[i], n).headlined(
                  // The dives bars are the last twelve months; say where they
                  // start. Other series carry no dates.
                  graphicStart: shown[i] == HomeKeyNumber.dives
                      ? ref
                            .watch(unitFormatterProvider)
                            .formatMonthYear(DateTime(now.year, now.month - 11))
                      : null,
                )
              : _tileFor(context, ref, shown[i], n),
      ];
    }
    if (tiles.isEmpty) return const SizedBox.shrink();

    final perRow = tilesPerRow(tier, tiles.length);
    final rows = <List<_Tile>>[
      if (tiles.first.headline) [tiles.first],
      for (var i = tiles.first.headline ? 1 : 0; i < tiles.length; i += perRow)
        tiles.sublist(i, math.min(i + perRow, tiles.length)),
    ];
    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: _gap),
          SizedBox(
            height: _rowHeight(context, headline: rows[r].first.headline),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < rows[r].length; j++) ...[
                  if (j > 0) const SizedBox(width: _gap),
                  Expanded(child: rows[r][j]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  _Tile _tileFor(
    BuildContext context,
    WidgetRef ref,
    HomeKeyNumber tile,
    HomeKeyNumbers n,
  ) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    // One decimal, dropped when it is zero: 42.1 and 30, not 30.0. In the
    // locale's own decimal separator, as the comparison lines are.
    String depth(double m) {
      final v = units.convertDepth(m);
      final rounded = (v * 10).round() / 10;
      return formatFixedForDisplay(
        rounded,
        rounded == rounded.roundToDouble() ? 0 : 1,
      );
    }

    switch (tile) {
      case HomeKeyNumber.dives:
        return _Tile(
          title: l10n.dashboard_key_dives,
          icon: Icons.scuba_diving_outlined,
          accentKey: HomeAccentKeys.dives,
          value: '${n.careerDives}',
          unit: '',
          // Nothing logged yet this year says nothing, as with species: a
          // "+0" in the accent colour would read as growth.
          comparison: (n.divesThisYear ?? 0) == 0
              ? null
              : l10n.dashboard_key_countThisYear(n.divesThisYear!),
          highlight: true,
          // A year with no dives in it has no bars to show.
          graphic: n.monthlySeries.any((v) => v > 0)
              ? HomeBars(n.monthlySeries, markEmpty: true)
              : null,
          semantics: '${n.careerDives}',
          onTap: () => context.push('/dives'),
        );
      case HomeKeyNumber.timeUnder:
        final hours = formatHomeHours(n.careerTimeSeconds);
        final yearSeconds = n.timeThisYearSeconds;
        return _Tile(
          title: l10n.dashboard_key_timeUnder,
          icon: Icons.timer_outlined,
          accentKey: HomeAccentKeys.dives,
          value: hours,
          highlight: true,
          unit: l10n.dashboard_key_hoursUnit,
          comparison: (yearSeconds ?? 0) == 0
              ? null
              : l10n.dashboard_key_hoursThisYear(formatHomeHours(yearSeconds!)),
          graphic: _recentBars(n.runtimeSeries),
          semantics: '$hours ${l10n.dashboard_key_hoursUnit}',
          onTap: () => context.push('/dives'),
        );
      case HomeKeyNumber.lastDive:
        final days = n.daysSinceLastDive!;
        final lastDate = n.lastDiveDate;
        // Its name or site, and its date; either may be missing.
        final where = [
          n.lastDiveTitle?.trim() ?? '',
          if (lastDate != null) units.formatDate(lastDate),
        ].where((part) => part.isNotEmpty).join(' · ');
        return _Tile(
          title: l10n.dashboard_key_lastDive,
          icon: Icons.event_available_outlined,
          accentKey: HomeAccentKeys.dives,
          value: '$days',
          unit: l10n.dashboard_key_daysUnit(days),
          comparison: where.isEmpty ? null : where,
          // Its depth and runtime join the line only where they fit: the
          // site and date matter more.
          comparisonExtra: [
            if (n.lastDiveMaxDepth case final d?) units.formatDepth(d),
            if (n.lastDiveRuntime case final r?) "${r.inMinutes}'",
          ].join(' · '),
          graphic: n.recentDays.isEmpty ? null : HomeDayStrip(n.recentDays),
          semantics: '$days ${l10n.dashboard_key_daysUnit(days)}',
          onTap: () => context.push('/dives/${n.lastDiveId}'),
        );
      case HomeKeyNumber.avgSac:
        final sac = n.sacLane == GasConsumptionLane.sac;
        double convert(double v) =>
            sac ? units.convertSac(v) : units.convertRmv(v);
        // The unit's own precision, as everywhere else SAC and RMV show:
        // whole psi a minute, and two places for cuft a minute, whose values
        // sit below one.
        final decimals = sac ? units.sacDecimals : units.rmvDecimals;
        final value = formatFixedForDisplay(convert(n.avgSac!), decimals);
        final change = n.avgSacChange;
        // Rounded before the sign is chosen, so a change too small to show
        // reads 0.0 rather than +0.0 or -0.0.
        final scale = math.pow(10, decimals);
        final shownChange = change == null
            ? null
            : (convert(change) * scale).round() / scale;
        final changeText = shownChange == null
            ? null
            : shownChange == 0
            ? formatFixedForDisplay(0, decimals)
            : (shownChange > 0 ? '+' : '') +
                  formatFixedForDisplay(shownChange, decimals);
        final unit = sac ? units.sacSymbol : units.rmvSymbol;
        return _Tile(
          title: sac ? l10n.dashboard_key_avgSac : l10n.dashboard_key_avgRmv,
          icon: Icons.air,
          accentKey: HomeAccentKeys.insights,
          value: value,
          unit: unit,
          comparison: changeText == null
              ? null
              : l10n.dashboard_key_vsPrevious(changeText),
          graphic: n.sacSeries.length > 1 ? HomeSparkline(n.sacSeries) : null,
          semantics: '$value $unit',
          onTap: () => context.push('/insights'),
        );
      case HomeKeyNumber.deepestThisYear:
        final deepestId = n.deepestDiveId;
        return _Tile(
          title: l10n.dashboard_key_deepestThisYear,
          icon: Icons.arrow_downward,
          accentKey: HomeAccentKeys.insights,
          value: depth(n.deepestThisYear!),
          unit: units.depthSymbol,
          // The dive's name or site; last year's deepest when it has
          // neither.
          comparison:
              n.deepestDiveTitle ??
              (n.deepestLastYear == null
                  ? null
                  : l10n.dashboard_key_lastYear(
                      units.formatDepth(n.deepestLastYear),
                    )),
          graphic: _recentBars(n.depthSeries, hanging: true),
          semantics: units.formatDepth(n.deepestThisYear),
          onTap: () => context.push(
            deepestId == null ? '/insights' : '/dives/$deepestId',
          ),
        );
      case HomeKeyNumber.nextTrip:
        final trip = n.nextTrip!;
        final tripDays = trip.daysUntilStart;
        return _Tile(
          title: l10n.dashboard_key_nextTrip,
          icon: Icons.flight_outlined,
          accentKey: HomeAccentKeys.trips,
          value: '$tripDays',
          unit: l10n.dashboard_key_daysUnit(tripDays),
          comparison: n.tripChecklistTotal == null
              ? trip.name
              : l10n.dashboard_key_tripChecklist(
                  trip.name,
                  n.tripChecklistDone!,
                  n.tripChecklistTotal!,
                ),
          graphic: n.tripProgress == null
              ? null
              : HomeTrack(n.tripProgress!, marker: true),
          semantics:
              '${trip.name}, $tripDays ${l10n.dashboard_key_daysUnit(tripDays)}',
          onTap: () => context.push('/trips/${trip.id}'),
        );
      case HomeKeyNumber.avgDepth:
        return _Tile(
          title: l10n.dashboard_key_avgDepth,
          icon: Icons.vertical_align_bottom,
          accentKey: HomeAccentKeys.insights,
          value: depth(n.avgDepthThisYear!),
          unit: units.depthSymbol,
          comparison: n.avgDepthLastYear == null
              ? null
              : l10n.dashboard_key_lastYear(
                  units.formatDepth(n.avgDepthLastYear),
                ),
          graphic: _recentBars(n.depthSeries, hanging: true),
          semantics: units.formatDepth(n.avgDepthThisYear),
          onTap: () => context.push('/insights'),
        );
      case HomeKeyNumber.species:
        return _Tile(
          title: l10n.dashboard_key_species,
          icon: MdiIcons.fish,
          accentKey: HomeAccentKeys.species,
          value: '${n.species}',
          unit: '',
          comparison: (n.newSpeciesThisYear ?? 0) == 0
              ? null
              : l10n.dashboard_key_countThisYear(n.newSpeciesThisYear!),
          highlight: true,
          graphic: n.newSpeciesShare == null
              ? null
              : HomeTrack(n.newSpeciesShare!),
          semantics: '${n.species}',
          onTap: () => context.push('/species'),
        );
    }
  }
}

/// Bars for the newest dives' [values], oldest first, or null for fewer than
/// two: one bar has nothing to compare with. A short log keeps to the newest
/// end of the [homeRecentDiveCount] places, so its few bars stay bars rather
/// than stretching into blocks.
Widget? _recentBars(List<double> values, {bool hanging = false}) =>
    values.length < 2
    ? null
    : HomeBars([
        for (var i = values.length; i < homeRecentDiveCount; i++) 0,
        ...values,
      ], hanging: hanging);

/// A tile's number: larger on a headline, at a tight line height.
TextStyle? _valueStyle(ThemeData theme, {required bool headline}) =>
    (headline ? theme.textTheme.headlineSmall : theme.textTheme.titleLarge)
        ?.copyWith(
          fontWeight: FontWeight.w600,
          height: 1.1,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

/// Hours from [seconds]: a decimal under ten, so a first 45-minute dive is
/// not "0", and whole hours from there. The choice is made on the value as
/// rounded for display, so 9.97 hours reads "10", not "10.0". In the
/// locale's decimal separator. Shared with the welcome banner so the two
/// never disagree on one screen.
String formatHomeHours(int seconds) {
  final exact = seconds / 3600;
  final tenths = (exact * 10).round() / 10;
  // Whole hours count down (10.9 is "10"), but never below the ten the
  // rounding reached.
  return tenths < 10
      ? formatFixedForDisplay(tenths, 1)
      : math.max(10, exact.floor()).toString();
}

/// One number tile: title, value with its unit, a comparison line, and a
/// small graphic beside the value where there is one and room for it.
class _Tile extends StatelessWidget {
  final String title;
  final IconData icon;

  /// The [HomeAccentKeys] area the tile belongs to.
  final String accentKey;
  final String value;
  final String unit;
  final String? comparison;

  /// More for the comparison line, shown after it only when the whole line
  /// fits the tile's width; dropped otherwise.
  final String? comparisonExtra;
  final Widget? graphic;
  final String semantics;

  /// Draws the comparison in the accent colour: for counts that grew this
  /// year, never for a change whose sign means better or worse.
  final bool highlight;
  final VoidCallback? onTap;
  final Widget? child;

  /// A full-row tile: a larger value, and a graphic as wide as the row lets
  /// it be.
  final bool headline;

  /// Where a headline's graphic starts, shown under it with "now"; the
  /// graphic then stands beside the whole text.
  final String? graphicStart;

  const _Tile({
    required this.title,
    required this.icon,
    required this.accentKey,
    required this.value,
    required this.unit,
    required this.semantics,
    this.comparison,
    this.comparisonExtra,
    this.graphic,
    this.onTap,
    this.child,
    this.highlight = false,
    this.headline = false,
    this.graphicStart,
  });

  _Tile headlined({String? graphicStart}) => _Tile(
    title: title,
    icon: icon,
    accentKey: accentKey,
    value: value,
    unit: unit,
    semantics: semantics,
    comparison: comparison,
    comparisonExtra: comparisonExtra,
    graphic: graphic,
    onTap: onTap,
    highlight: highlight,
    headline: true,
    graphicStart: graphicStart,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final valueStyle = _valueStyle(theme, headline: headline);
    final number = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: value),
          if (unit.isNotEmpty)
            TextSpan(
              text: ' $unit',
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      // A large number, so the accent clears the 3:1 that large text needs;
      // the small lines under it do not take it.
      style: valueStyle?.copyWith(color: homeAccent(theme, accentKey)),
    );
    final graphic = this.graphic;
    // Only a graphic with labels under it stands beside the whole text. Any
    // other shares just the number's line, so the line under it, which may
    // hold a site and a date, keeps the tile's full width.
    final beside = graphic != null && graphicStart != null;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (graphic == null || beside)
          number
        else
          _NumberWithGraphic(
            number: number,
            graphic: graphic,
            height: homeTextLineHeight(context, valueStyle),
            maxWidth: headline ? double.infinity : 160,
          ),
        if (comparison != null)
          _FitOrDrop(
            short: comparison!,
            full: (comparisonExtra ?? '').isEmpty
                ? null
                : '${comparison!} · ${comparisonExtra!}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: highlight ? theme.colorScheme.primary : muted,
            ),
          ),
      ],
    );

    return HomePanel(
      icon: icon,
      accentKey: accentKey,
      title: title,
      semanticsValue: semantics,
      onTap: onTap,
      // A graphic beside the text takes the height of its box; the rest let
      // taller text be clipped.
      fit: beside ? HomePanelFit.fill : HomePanelFit.clip,
      child:
          child ??
          (beside
              ? CustomMultiChildLayout(
                  delegate: _TextBesideGraphic(Directionality.of(context)),
                  children: [
                    LayoutId(id: _TextBesideGraphic.text, child: text),
                    LayoutId(
                      id: _TextBesideGraphic.graphic,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: graphic),
                          if (graphicStart != null)
                            // The graphic runs oldest to newest left to right in
                            // every language, so its labels do too.
                            DefaultTextStyle.merge(
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: muted,
                              ),
                              maxLines: 1,
                              child: Row(
                                textDirection: TextDirection.ltr,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      graphicStart!,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      context.l10n.dashboard_key_now,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                )
              : text),
    );
  }
}

/// Lays a headline's text out at its own size on the left, at most half the
/// width, and gives its graphic the rest of the row beside it. The graphic is
/// not shown when less than [minWidth] is left.
class _TextBesideGraphic extends MultiChildLayoutDelegate {
  /// Puts the text on the reading side: the left, or the right in a
  /// right-to-left language, as the panel title above it is.
  final TextDirection direction;

  _TextBesideGraphic(this.direction);

  static const text = 'text';
  static const graphic = 'graphic';
  static const double gap = 14;
  static const double minWidth = 40;

  @override
  void performLayout(Size size) {
    final textSize = layoutChild(
      text,
      BoxConstraints(maxWidth: size.width / 2),
    );
    final rtl = direction == TextDirection.rtl;
    final top = math.max(0.0, size.height - textSize.height);
    positionChild(text, Offset(rtl ? size.width - textSize.width : 0, top));
    final width = size.width - textSize.width - gap;
    layoutChild(
      graphic,
      BoxConstraints.tight(
        width >= minWidth ? Size(width, size.height) : Size.zero,
      ),
    );
    positionChild(graphic, Offset(rtl ? 0 : textSize.width + gap, 0));
  }

  @override
  bool shouldRelayout(_TextBesideGraphic oldDelegate) =>
      oldDelegate.direction != direction;
}

/// A tile's number with its graphic at the far end of the same line, at most
/// [maxWidth] wide. The number takes the width it needs; the graphic is not
/// shown when less than [_minWidth] is left beside it.
class _NumberWithGraphic extends StatelessWidget {
  final Widget number;
  final Widget graphic;

  /// The number's own line height, which the graphic keeps to.
  final double height;
  final double maxWidth;

  const _NumberWithGraphic({
    required this.number,
    required this.graphic,
    required this.height,
    required this.maxWidth,
  });

  static const double _minWidth = 36;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth),
          child: number,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, left) {
              final room = left.maxWidth - Spacing.s12;
              if (room < _minWidth) return const SizedBox.shrink();
              return Align(
                alignment: AlignmentDirectional.centerEnd,
                heightFactor: 1,
                child: SizedBox(
                  width: math.min(room, maxWidth),
                  height: height,
                  child: graphic,
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

/// Exposed for the settings sub-page: a tile's name in the diver's language.
/// The gas tile takes the name Home shows it by, from the diver's [lane].
String homeKeyNumberLabel(
  AppLocalizations l10n,
  HomeKeyNumber tile, {
  required GasConsumptionLane lane,
}) => switch (tile) {
  HomeKeyNumber.dives => l10n.dashboard_key_dives,
  HomeKeyNumber.timeUnder => l10n.dashboard_key_timeUnder,
  HomeKeyNumber.lastDive => l10n.dashboard_key_lastDive,
  HomeKeyNumber.avgSac =>
    lane == GasConsumptionLane.sac
        ? l10n.dashboard_key_avgSac
        : l10n.dashboard_key_avgRmv,
  HomeKeyNumber.deepestThisYear => l10n.dashboard_key_deepestThisYear,
  HomeKeyNumber.nextTrip => l10n.dashboard_key_nextTrip,
  HomeKeyNumber.avgDepth => l10n.dashboard_key_avgDepth,
  HomeKeyNumber.species => l10n.dashboard_key_species,
};

/// One line of text: [full] where it fits the width on one line, else
/// [short] (elided if even that is too long).
class _FitOrDrop extends StatelessWidget {
  final String short;
  final String? full;
  final TextStyle? style;

  const _FitOrDrop({required this.short, required this.full, this.style});

  @override
  Widget build(BuildContext context) {
    Text line(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final full = this.full;
    if (full == null) return line(short);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(
            text: full,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        return line(fits ? full : short);
      },
    );
  }
}
