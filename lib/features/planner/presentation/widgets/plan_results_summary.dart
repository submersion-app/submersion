import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/utils/text_measure.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_issue_grouping.dart';
import 'package:submersion/features/planner/presentation/info/plan_results_info.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_headline_figures.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_warnings_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/shared/widgets/remeasured_on_font_change.dart';

/// Headline results whose height follows content rather than a card aspect ratio.
class PlanResultsSummary extends StatelessWidget {
  const PlanResultsSummary({super.key, required this.outcome, this.figures});

  final PlanOutcome outcome;

  /// Optional chart headline figures, which may be from the selected bailout
  /// rather than the authored plan shown by [outcome].
  final PlanHeadlineFigures? figures;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inDeco = figures?.owesDecompression ?? outcome.owesDecompression;
    String minutes(int seconds) => "${(seconds / 60).round()}'";
    final cnsEnd = figures?.cnsEnd ?? outcome.cnsEnd;
    String wholeMinutes(
      int seconds,
      int? figureMinutes, {
      bool clampNegative = false,
    }) {
      if (figureMinutes == null) return minutes(seconds);
      final displayedMinutes = clampNegative && figureMinutes < 0
          ? 0
          : figureMinutes;
      return "$displayedMinutes'";
    }

    final metrics = [
      _Metric(
        label: context.l10n.divePlanner_label_runtime,
        value: wholeMinutes(
          figures?.runtimeSeconds ?? outcome.runtimeSeconds,
          figures?.runtimeMinutes,
        ),
        stale: figures?.stale ?? false,
      ),
      _Metric(
        label: inDeco
            ? context.l10n.divePlanner_label_tts
            : context.l10n.divePlanner_label_ndl,
        value: wholeMinutes(
          inDeco
              ? (figures?.ttsSeconds ?? outcome.ttsAtBottom)
              : (figures?.ndlSeconds ?? outcome.ndlAtBottom),
          inDeco ? figures?.ttsMinutes : figures?.ndlMinutes,
          clampNegative: !inDeco,
        ),
        stale: figures?.stale ?? false,
      ),
      // CNS is an untranslatable acronym (same precedent as CCR).
      _Metric(
        label: 'CNS',
        value: '${cnsEnd.round()}%',
        stale: figures?.stale ?? false,
      ),
      _Metric(
        label: context.l10n.divePlanner_label_warnings,
        value: '${groupPlanIssues(outcome.issues).length}',
        warning: outcome.issues.isNotEmpty,
        onTap: () => _showWarnings(context),
      ),
    ];

    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      // The columns are sized from the words' widths, which change when a font
      // arrives late: a theme's own, or a web fallback for a language's glyphs.
      child: RemeasuredOnFontChange(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Keep larger text readable rather than shrinking it to fit four
            // columns. The help button retains its own 48 px touch target.
            final widths = _columnWidths([
              for (final metric in metrics) metric.minWidth(context),
            ], constraints.maxWidth - Spacing.s48);
            final columns = widths.length;
            return Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        var start = 0;
                        start < metrics.length;
                        start += columns
                      )
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < columns - 1; i++)
                                SizedBox(
                                  width: widths[i],
                                  child: metrics[start + i],
                                ),
                              // The last takes what is left, so rounding never
                              // overflows the row.
                              Expanded(child: metrics[start + columns - 1]),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                InfoButton(
                  title: context.l10n.divePlanner_tab_results,
                  content: (context) => planResultsTilesInfo(
                    context.l10n,
                    infoUnits(context),
                    inDeco: inDeco,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The widths of the most columns, of four, two or one, that show every
  /// metric without splitting a word. [minWidths] are the metrics' own least
  /// widths, in order.
  ///
  /// The columns are equal where that leaves each enough. Otherwise each gets
  /// its least width and an equal share of the rest: in most languages the
  /// Warnings label needs far more room than TTS or CNS.
  static List<double> _columnWidths(List<double> minWidths, double available) {
    for (final columns in const [4, 2]) {
      final least = [
        for (var column = 0; column < columns; column++)
          [
            for (var i = column; i < minWidths.length; i += columns)
              minWidths[i],
          ].reduce(math.max),
      ];
      final spare = available - least.reduce((a, b) => a + b);
      if (spare < 0) continue;
      final equal = available / columns;
      return least.every((width) => width <= equal)
          ? List.filled(columns, equal)
          : [for (final width in least) width + spare / columns];
    }
    return [available];
  }

  void _showWarnings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      // Over the whole app, as the info sheet beside it opens: the shell's own
      // navigator ends above the bottom navigation bar, where a sheet sized to
      // the screen would cover the page and leave the bar live.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _WarningsSheet(),
    );
  }
}

/// The plan's warnings, kept current while the sheet is open: the worst-case
/// bailout's own warnings join the list only once its calculation is done.
class _WarningsSheet extends ConsumerWidget {
  const _WarningsSheet();

  /// How much of the screen the list may take. The rest keeps the page showing
  /// above the sheet, to tap when the list is too long to fit.
  static const _maxHeightFactor = 0.85;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maxHeight = MediaQuery.sizeOf(context).height * _maxHeightFactor;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s24,
          0,
          Spacing.s24,
          Spacing.s24,
        ),
        child: SafeArea(
          top: false,
          child: PlanWarningsSection(
            issues: ref.watch(
              activePlanOutcomeProvider.select((outcome) => outcome.issues),
            ),
            units: ref.watch(unitFormatterProvider),
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.warning = false,
    this.onTap,
    this.stale = false,
  });

  final String label;
  final String value;
  final bool warning;
  final VoidCallback? onTap;
  final bool stale;

  static const double _inset = Spacing.s4;
  static const double _dividerWidth = 1;
  static const double _iconSize = 14;
  static const double _iconGap = Spacing.s4;

  static TextStyle? _labelStyle(ThemeData theme) =>
      theme.textTheme.labelSmall?.copyWith(fontSize: 10, letterSpacing: 0);

  static TextStyle? _valueStyle(ThemeData theme) =>
      theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);

  /// The least width that draws the value on one line and splits no word of
  /// the label. Measured at the text's own size: a text scaler maps font
  /// sizes, and Android's leaves large ones alone, so it cannot scale a width.
  double minWidth(BuildContext context) {
    final theme = Theme.of(context);
    // As [Text] applies the system's bold text setting, and the text spacing
    // a browser sets.
    final system = TextStyle(
      fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
      letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
      wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
    );
    double measure(String text, TextStyle? style) {
      return measureSingleLine(
        text,
        DefaultTextStyle.of(context).style.merge(style).merge(system),
        direction: Directionality.of(context),
        scaler: MediaQuery.textScalerOf(context),
      ).width;
    }

    final icons =
        (warning ? _iconSize + _iconGap : 0) + (onTap != null ? _iconSize : 0);
    return [
          for (final word in label.toUpperCase().split(' '))
            measure(word, _labelStyle(theme)),
          measure(value, _valueStyle(theme)) + icons,
        ].reduce(math.max) +
        2 * _inset +
        _dividerWidth;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = warning ? scheme.error : scheme.onSurface;
    // One announcement per metric. The tap and the keyboard focus come from the
    // InkWell, so only the texts and icons under it are left out.
    final metric = Semantics(
      container: true,
      label: '$label: $value',
      button: onTap != null,
      child: Ink(
        decoration: BoxDecoration(
          color: warning
              ? Color.alphaBlend(
                  scheme.error.withValues(alpha: 0.12),
                  scheme.surface,
                )
              : null,
          border: BorderDirectional(
            end: BorderSide(color: scheme.outlineVariant, width: _dividerWidth),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(
                horizontal: _inset,
                vertical: Spacing.s8,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label.toUpperCase(),
                    style: _labelStyle(theme)?.copyWith(
                      color: warning ? color : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (warning) ...[
                        Icon(
                          Icons.warning_amber_rounded,
                          size: _iconSize,
                          color: color,
                        ),
                        const SizedBox(width: _iconGap),
                      ],
                      Flexible(
                        child: Text(
                          value,
                          style: _valueStyle(theme)?.copyWith(color: color),
                        ),
                      ),
                      if (onTap != null)
                        Icon(
                          Icons.chevron_right,
                          size: _iconSize,
                          color: color,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return stale ? Opacity(opacity: 0.5, child: metric) : metric;
  }
}
