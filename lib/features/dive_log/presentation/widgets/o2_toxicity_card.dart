import 'package:flutter/material.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_card_title.dart';
import 'package:submersion/features/dive_log/presentation/widgets/esot_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/otu_limit_progress_row.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/features/dive_log/presentation/info/o2_toxicity_info.dart';

/// Fill and label of the solid WARNING / CRITICAL badge.
///
/// Critical takes the theme's error pair; warning takes the amber status
/// accent, whose onAccent flips with brightness. A fixed white label read at
/// about 2:1 on orange and on the light error tone of dark themes.
({Color fill, Color label}) _badgeColors(
  BuildContext context, {
  required bool critical,
}) {
  if (critical) {
    final scheme = Theme.of(context).colorScheme;
    return (fill: scheme.error, label: scheme.onError);
  }
  final warn = StatusColors.of(context).warn;
  return (fill: warn.accent, label: warn.onAccent);
}

/// Card displaying oxygen toxicity information (CNS% and OTU).
class O2ToxicityCard extends StatelessWidget {
  /// Oxygen exposure data
  final O2Exposure exposure;

  /// Whether to show detailed breakdown
  final bool showDetails;

  /// Whether to show the header row (title + warning badge)
  final bool showHeader;

  /// Whether to wrap content in a Card
  final bool useCard;

  /// OTU over the run of consecutive diving days, null until loaded. The live
  /// readout passes the run as of today, null once it has ended.
  final OtuRun? otuRun;

  /// CNS% right now, decayed since [exposure]'s dive ended. Null on the
  /// dive's own view.
  ///
  /// Set when the card is a live readout projected forward from the diver's
  /// most recent dive (see `CnsOtuPage`) rather than a view of that dive.
  /// The CNS reading, its bar and the warning badge then follow this value,
  /// while [exposure] stays the dive's own record: its start and delta read
  /// as "before last dive" and "last dive", and its OTU row as "Last dive".
  final double? liveCns;

  /// Whether to say so when [exposure]'s CNS is a minimum. The live readout
  /// clears this once the unknown dive behind it is outside the recovery
  /// window, however long its OTU keeps the card on screen.
  final bool showCnsMinimumNote;

  /// ESOT (DMAC 35) with its chain and run, null until loaded (#5254).
  final EsotStatus? esotStatus;

  /// Unit preferences, so the max-ppO2 depth renders in m or ft.
  ///
  /// Passed rather than read from a provider: this widget is a plain
  /// StatelessWidget and adding a provider dependency would require every
  /// consumer test to supply a ProviderScope.
  final UnitFormatter units;

  const O2ToxicityCard({
    super.key,
    required this.exposure,
    required this.units,
    this.showDetails = true,
    this.showHeader = true,
    this.useCard = true,
    this.otuRun,
    this.liveCns,
    this.showCnsMinimumNote = true,
    this.esotStatus,
  });

  bool get _isLive => liveCns != null;

  /// The CNS% the card reads out: live when projected, else the dive's end.
  double get _shownCns => liveCns ?? exposure.cnsEnd;

  bool get _cnsWarning => _shownCns >= O2Exposure.cnsWarningPercent;

  bool get _cnsCritical => _shownCns >= O2Exposure.cnsCriticalPercent;

  // ppO2 warning/critical is a peak the dive already reached and ended. On
  // the live readout only the still-decaying CNS% can justify a "current"
  // warning; a ppO2 badge (with showDetails:false hiding the peak) would flag
  // a past event with no visible reason why.
  bool get _ppO2Warning => !_isLive && exposure.ppO2Warning;

  bool get _ppO2Critical => !_isLive && exposure.ppO2Critical;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final badge = _badgeColors(
      context,
      critical: _cnsCritical || _ppO2Critical,
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header
        if (showHeader) ...[
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(Icons.air, size: 20, color: colorScheme.primary),
              ),
              const SizedBox(width: 8),
              Text(
                context.l10n.diveLog_o2tox_title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (_cnsWarning || _ppO2Warning)
                Semantics(
                  label: _cnsCritical || _ppO2Critical
                      ? context.l10n.diveLog_o2tox_semantics_criticalWarning
                      : context.l10n.diveLog_o2tox_semantics_warning,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badge.fill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _cnsCritical || _ppO2Critical
                          ? context.l10n.diveLog_detail_badge_critical
                          : context.l10n.diveLog_detail_badge_warning,
                      style: textTheme.labelSmall?.copyWith(
                        color: badge.label,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              HeaderInfoButton(
                title: context.l10n.diveLog_o2tox_title,
                content: (context) => o2ToxicityInfo(
                  context.l10n,
                  infoUnits(context),
                  showsDetails: showDetails,
                  showsTimeAbove:
                      exposure.timeAboveWarning > 0 ||
                      exposure.timeAboveCritical > 0,
                  showsEsot: esotStatus != null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],

        // CNS Progress
        _buildCnsProgress(context),
        const SizedBox(height: 16),

        // OTU Display
        _buildOtuDisplay(context),

        if (esotStatus case final esot?) ...[
          const SizedBox(height: 16),
          EsotSection(status: esot, showThisDive: !_isLive),
        ],

        // Detailed breakdown
        if (showDetails) ...[
          const Divider(height: 24),
          _buildDetailsSection(context),
        ],
      ],
    );

    if (!useCard) {
      return Padding(padding: const EdgeInsets.all(16), child: content);
    }

    return Card(
      child: Padding(padding: const EdgeInsets.all(16), child: content),
    );
  }

  Widget _buildCnsProgress(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Determine color based on CNS level
    Color getProgressColor() {
      if (_shownCns >= 100) return colorScheme.error;
      if (_shownCns >= 80) return Colors.orange;
      if (_shownCns >= 50) return Colors.amber;
      return Colors.green;
    }

    final cnsText = '${_shownCns.toStringAsFixed(0)}%';

    return Semantics(
      label: statLabel(
        name: context.l10n.diveLog_o2tox_cnsOxygenClock,
        value: cnsText,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.l10n.diveLog_o2tox_cnsOxygenClock,
                style: textTheme.bodyMedium,
              ),
              Text(
                cnsText,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: getProgressColor(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: context.l10n.o2Toxicity_cnsProgressSemantics(
              _shownCns.toStringAsFixed(0),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (_shownCns / 100).clamp(0.0, 1.0),
                minHeight: 12,
                backgroundColor: colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(getProgressColor()),
              ),
            ),
          ),
          const SizedBox(height: 4),
          // Wrap, not Row: the live-readout wording ("Vor letztem Tauchgang:
          // 0%" / "Letzter Tauchgang: +43.0%") runs noticeably longer than
          // the dive-detail wording this row also serves ("Start: 0%" /
          // "+43.0% bei diesem Tauchgang"), and both sides can be long at
          // once. A fixed-width split (Expanded/Flexible + ellipsis) made
          // both sides cut off mid-word on a narrow card. spaceBetween keeps
          // the wide-screen layout (label left, delta far right) when both
          // fit on one line; when the row is too narrow for that, each Text
          // becomes its own single-child run and renders in full,
          // left-aligned, on its own line -- WrapAlignment only spaces
          // multiple children apart within a run, so a lone child has
          // nothing to space against.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 2,
            children: [
              Text(
                _isLive
                    ? context.l10n.o2Toxicity_lastDiveStart(
                        exposure.cnsStart.toStringAsFixed(0),
                      )
                    : context.l10n.diveLog_o2tox_startPercent(
                        exposure.cnsStart.toStringAsFixed(0),
                      ),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                _isLive
                    ? context.l10n.o2Toxicity_lastDiveDelta(
                        exposure.cnsDelta.toStringAsFixed(1),
                      )
                    : context.l10n.diveLog_o2tox_deltaDive(
                        exposure.cnsDelta.toStringAsFixed(1),
                      ),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (exposure.cnsIsMinimum && showCnsMinimumNote) ...[
            const SizedBox(height: 2),
            Text(
              context.l10n.diveLog_o2tox_cnsMinimumNote,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOtuDisplay(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final run = otuRun ?? (_isLive ? null : exposure.ownDayOtuRun);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveLog_o2tox_oxygenToleranceUnits,
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),

        // This Dive
        _buildOtuRow(
          context,
          label: _isLive
              ? context.l10n.o2Toxicity_lastDive
              : context.l10n.o2Toxicity_thisDive,
          value: exposure.otu,
          textTheme: textTheme,
          colorScheme: colorScheme,
        ),
        if (run != null) ...[
          const SizedBox(height: Spacing.s6),

          // The day against what the run leaves it (#5215)
          OtuLimitProgressRow(
            label: context.l10n.o2Toxicity_daily,
            value: run.dayOtu,
            limit: run.dayLimit,
          ),
          const SizedBox(height: Spacing.s6),

          // Consecutive diving days against the REPEX total
          OtuLimitProgressRow(
            label: otuRunLabel(context.l10n, run),
            value: run.otu,
            limit: run.runLimit,
          ),
        ],
      ],
    );
  }

  Widget _buildOtuRow(
    BuildContext context, {
    required String label,
    required double value,
    required TextTheme textTheme,
    required ColorScheme colorScheme,
  }) {
    return Semantics(
      label: context.l10n.o2Toxicity_otuValueSemantics(
        label,
        value.toStringAsFixed(0),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${value.toStringAsFixed(0)} OTU',
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveLog_o2tox_details,
          style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _buildDetailRow(
          context,
          context.l10n.diveLog_o2tox_label_maxPpO2,
          exposure.maxPpO2Formatted,
          icon: Icons.trending_up,
          valueColor: exposure.ppO2Critical
              ? colorScheme.error
              : exposure.ppO2Warning
              ? Colors.orange
              : null,
        ),
        _buildDetailRow(
          context,
          context.l10n.diveLog_o2tox_label_maxPpO2Depth,
          units.formatDepth(exposure.maxPpO2Depth, decimals: 1),
          icon: Icons.vertical_align_bottom,
        ),
        if (exposure.timeAboveWarning > 0)
          _buildDetailRow(
            context,
            context.l10n.diveLog_o2tox_label_timeAboveLimit(
              formatRoundedForInput(exposure.warningThreshold, 1),
            ),
            _formatDuration(context.l10n, exposure.timeAboveWarning),
            icon: Icons.timer,
            valueColor: Colors.orange,
          ),
        if (exposure.timeAboveCritical > 0)
          _buildDetailRow(
            context,
            context.l10n.diveLog_o2tox_label_timeAboveLimit(
              formatRoundedForInput(exposure.criticalThreshold, 1),
            ),
            _formatDuration(context.l10n, exposure.timeAboveCritical),
            icon: Icons.warning,
            valueColor: colorScheme.error,
          ),
      ],
    );
  }

  Widget _buildDetailRow(
    BuildContext context,
    String label,
    String value, {
    IconData? icon,
    Color? valueColor,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      label: '$label: $value',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            if (icon != null) ...[
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              value,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                color: valueColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(AppLocalizations l10n, int seconds) {
    if (seconds < 60) return l10n.formatter_duration_seconds('$seconds');
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    if (secs == 0) return l10n.formatter_duration_minutes('$minutes');
    return l10n.formatter_duration_minutesSeconds('$minutes', '$secs');
  }
}

/// Compact panel showing all O2 toxicity data in a condensed card format.
///
/// Designed to fit alongside the dive profile chart (~150px height).
class CompactO2ToxicityPanel extends StatelessWidget {
  /// Oxygen exposure data
  final O2Exposure exposure;

  /// Currently selected ppO2 value from the dive profile cursor
  final double? selectedPpO2;

  /// Currently selected CNS% value from the dive profile cursor
  final double? selectedCns;

  /// Currently selected OTU value from the dive profile cursor
  final double? selectedOtu;

  /// Optional subtitle text (e.g. "@3:42")
  final String? subtitle;

  /// OTU over the run of consecutive diving days, null until loaded.
  final OtuRun? otuRun;

  /// ESOT (DMAC 35) with its chain and run, null until loaded (#5254).
  final EsotStatus? esotStatus;

  /// The dive's own ESOT at the profile cursor.
  final double? selectedEsot;

  /// Whether to wrap content in a Card
  final bool useCard;

  const CompactO2ToxicityPanel({
    super.key,
    required this.exposure,
    this.selectedPpO2,
    this.selectedCns,
    this.selectedOtu,
    this.subtitle,
    this.otuRun,
    this.esotStatus,
    this.selectedEsot,
    this.useCard = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header row
        _buildHeader(context, colorScheme, textTheme),
        const SizedBox(height: 8),

        // CNS progress section
        _buildCnsProgress(context, colorScheme, textTheme),
        const SizedBox(height: 6),

        // OTU progress bars (Daily + days in a row)
        _buildOtuProgress(context, colorScheme, textTheme),
        const SizedBox(height: 4),

        if (esotStatus case final esot?) ...[
          const SizedBox(height: 4),
          EsotSection(
            status: esot,
            selectedEsot: selectedEsot,
            ownEsot: exposure.esot,
          ),
          const SizedBox(height: 8),
        ],

        // ppO2 metrics row
        _buildPpO2Row(context, colorScheme, textTheme),

        // Time above thresholds (only if > 0)
        if (exposure.timeAboveWarning > 0 ||
            exposure.timeAboveCritical > 0) ...[
          const SizedBox(height: 4),
          _buildTimeAboveThresholds(context, colorScheme, textTheme),
        ],
      ],
    );

    if (!useCard) return content;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: content,
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final isCritical = exposure.cnsCritical || exposure.ppO2Critical;
    final isWarning = exposure.cnsWarning || exposure.ppO2Warning;
    final badge = _badgeColors(context, critical: isCritical);

    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(Icons.air, size: 16, color: colorScheme.primary),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: CompactCardTitle(
            title: context.l10n.diveLog_detail_section_oxygenToxicity,
            cursorTime: subtitle,
            trailing: [
              if (isWarning) ...[
                const SizedBox(width: 6),
                Semantics(
                  label: isCritical
                      ? context.l10n.diveLog_o2tox_semantics_criticalWarning
                      : context.l10n.diveLog_o2tox_semantics_warning,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: badge.fill,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isCritical
                          ? context.l10n.diveLog_detail_badge_critical
                          : context.l10n.diveLog_detail_badge_warning,
                      style: textTheme.labelSmall?.copyWith(
                        color: badge.label,
                        fontWeight: FontWeight.bold,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        HeaderInfoButton(
          title: context.l10n.diveLog_detail_section_oxygenToxicity,
          height: 20,
          content: (context) => o2ToxicityInfo(
            context.l10n,
            infoUnits(context),
            showsDetails: true,
            showsTimeAbove:
                exposure.timeAboveWarning > 0 || exposure.timeAboveCritical > 0,
            showsEsot: esotStatus != null,
          ),
        ),
      ],
    );
  }

  Widget _buildCnsProgress(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    Color getCnsColor(double cns) {
      if (cns >= 100) return colorScheme.error;
      if (cns >= 80) return Colors.orange;
      if (cns >= 50) return Colors.amber;
      return Colors.green;
    }

    final endColor = getCnsColor(exposure.cnsEnd);

    // CNS added from start to the selected cursor point
    final selectedDelta = selectedCns != null
        ? selectedCns! - exposure.cnsStart
        : null;

    // Display: "12% / 18%" when hovering (current / max), just "18%" otherwise
    final cnsDisplay = selectedCns != null
        ? '${selectedCns!.toStringAsFixed(0)}% / ${exposure.cnsEnd.toStringAsFixed(0)}%'
        : exposure.cnsFormatted;
    final cnsDisplayColor = getCnsColor(
      selectedCns != null ? selectedCns! : exposure.cnsEnd,
    );

    return Semantics(
      label: statLabel(
        name: context.l10n.diveLog_o2tox_cnsOxygenClock,
        value: cnsDisplay,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.l10n.diveLog_o2tox_cnsOxygenClock,
                style: textTheme.bodyMedium,
              ),
              Text(
                cnsDisplay,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: cnsDisplayColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _buildStackedCnsBar(
            colorScheme: colorScheme,
            endColor: endColor,
            selectedDelta: selectedDelta,
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.l10n.diveLog_o2tox_startPercent(
                  exposure.cnsStart.toStringAsFixed(0),
                ),
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                context.l10n.diveLog_o2tox_deltaDive(
                  exposure.cnsDelta.toStringAsFixed(1),
                ),
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (exposure.cnsIsMinimum) ...[
            const SizedBox(height: 2),
            Text(
              context.l10n.diveLog_o2tox_cnsMinimumNote,
              style: textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Builds the stacked CNS bar with up to four layers:
  ///   1. Background track (full width)
  ///   2. Green bar: total CNS at end of dive
  ///   3. Primary overlay: CNS added during dive up to cursor point
  ///   4. Start segment: residual CNS from prior dives (always visible)
  Widget _buildStackedCnsBar({
    required ColorScheme colorScheme,
    required Color endColor,
    required double? selectedDelta,
  }) {
    const barHeight = 20.0;
    const barRadius = BorderRadius.all(Radius.circular(6));

    final endFraction = (exposure.cnsEnd / 100).clamp(0.0, 1.0);
    final startFraction = (exposure.cnsStart / 100).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: barRadius,
      child: SizedBox(
        height: barHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;

            return Stack(
              children: [
                // Background track
                Container(
                  width: totalWidth,
                  height: barHeight,
                  color: colorScheme.surfaceContainerHighest,
                ),
                // Green bar: total CNS at end of dive
                Container(
                  width: totalWidth * endFraction,
                  height: barHeight,
                  color: endColor,
                ),
                // Primary overlay: CNS added during dive up to cursor point
                if (selectedDelta != null && selectedDelta > 0)
                  Positioned(
                    left: totalWidth * startFraction,
                    child: Container(
                      width:
                          totalWidth *
                          (selectedDelta / 100).clamp(0.0, 1.0 - startFraction),
                      height: barHeight,
                      color: colorScheme.primary,
                    ),
                  ),
                // Start segment: residual CNS from prior dives (always on top)
                if (startFraction > 0)
                  Container(
                    width: totalWidth * startFraction,
                    height: barHeight,
                    color: Colors.blueGrey,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOtuProgress(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final run = otuRun ?? exposure.ownDayOtuRun;

    // Daily data: the day against what the run leaves it (#5215)
    final dailyTotal = run.dayOtu;
    final dailyPrior = (dailyTotal - exposure.otu).clamp(0.0, double.infinity);
    final dailyPct = run.dayPercent;
    final dailyColor = _getOtuLimitColor(dailyPct, colorScheme);

    // Consecutive diving days against the REPEX total
    final weeklyTotal = run.otu;
    final weeklyPrior = (weeklyTotal - exposure.otu).clamp(
      0.0,
      double.infinity,
    );
    final weeklyPct = run.runPercent;
    final weeklyColor = _getOtuLimitColor(weeklyPct, colorScheme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveLog_o2tox_oxygenToleranceUnits,
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),

        // Daily OTU bar
        _buildOtuBarSection(
          l10n: context.l10n,
          colorScheme: colorScheme,
          textTheme: textTheme,
          label: context.l10n.o2Toxicity_daily,
          total: dailyTotal,
          limit: run.dayLimit,
          prior: dailyPrior,
          thisDive: exposure.otu,
          percent: dailyPct,
          color: dailyColor,
          priorLabel: context.l10n.o2Toxicity_start(
            dailyPrior.toStringAsFixed(0),
          ),
        ),
        const SizedBox(height: 8),

        // Consecutive diving days bar
        _buildOtuBarSection(
          l10n: context.l10n,
          colorScheme: colorScheme,
          textTheme: textTheme,
          label: otuRunLabel(context.l10n, run),
          total: weeklyTotal,
          limit: run.runLimit,
          prior: weeklyPrior,
          thisDive: exposure.otu,
          percent: weeklyPct,
          color: weeklyColor,
          priorLabel: context.l10n.o2Toxicity_prior(
            weeklyPrior.toStringAsFixed(0),
          ),
        ),
      ],
    );
  }

  Widget _buildOtuBarSection({
    required AppLocalizations l10n,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required String label,
    required double total,
    required double limit,
    required double prior,
    required double thisDive,
    required double percent,
    required Color color,
    required String priorLabel,
  }) {
    // Header value: "cursor / total / limit" or "total / limit"
    final String headerValue;
    if (selectedOtu != null) {
      headerValue =
          '${selectedOtu!.toStringAsFixed(0)} / '
          '${total.toStringAsFixed(0)} / '
          '${limit.toStringAsFixed(0)} OTU';
    } else {
      headerValue =
          '${total.toStringAsFixed(0)} / ${limit.toStringAsFixed(0)} OTU';
    }

    return Semantics(
      label: l10n.o2Toxicity_otuSemantics(
        label,
        total.toStringAsFixed(0),
        limit.toStringAsFixed(0),
        percent.toStringAsFixed(0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: textTheme.bodySmall),
              Text(
                headerValue,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Stacked bar
          _buildStackedOtuBar(
            colorScheme: colorScheme,
            endColor: color,
            // Nothing left for the day (a 0 limit) reads as full.
            totalFraction: limit > 0 ? (total / limit).clamp(0.0, 1.0) : 1.0,
            priorFraction: limit > 0 ? (prior / limit).clamp(0.0, 1.0) : 1.0,
            selectedDelta: selectedOtu,
            limit: limit,
          ),
          const SizedBox(height: 2),

          // Footer row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                priorLabel,
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                l10n.o2Toxicity_addedThisDive(thisDive.toStringAsFixed(0)),
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Builds the stacked OTU bar with up to four layers:
  ///   1. Background track (full width = limit)
  ///   2. Colored bar: total OTU as fraction of limit
  ///   3. Primary overlay: OTU at cursor point during this dive
  ///   4. Prior segment: OTU from prior dives (always visible)
  Widget _buildStackedOtuBar({
    required ColorScheme colorScheme,
    required Color endColor,
    required double totalFraction,
    required double priorFraction,
    required double? selectedDelta,
    required double limit,
  }) {
    const barHeight = 16.0;
    const barRadius = BorderRadius.all(Radius.circular(5));

    return ClipRRect(
      borderRadius: barRadius,
      child: SizedBox(
        height: barHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;

            return Stack(
              children: [
                // Background track
                Container(
                  width: totalWidth,
                  height: barHeight,
                  color: colorScheme.surfaceContainerHighest,
                ),
                // Colored bar: total OTU as fraction of limit
                Container(
                  width: totalWidth * totalFraction,
                  height: barHeight,
                  color: endColor,
                ),
                // Primary overlay: OTU at cursor point
                if (selectedDelta != null && selectedDelta > 0)
                  Positioned(
                    left: totalWidth * priorFraction,
                    child: Container(
                      width:
                          totalWidth *
                          (selectedDelta / limit).clamp(
                            0.0,
                            1.0 - priorFraction,
                          ),
                      height: barHeight,
                      color: colorScheme.primary,
                    ),
                  ),
                // Prior segment: OTU from prior dives (always on top)
                if (priorFraction > 0)
                  Container(
                    width: totalWidth * priorFraction,
                    height: barHeight,
                    color: Colors.blueGrey,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPpO2Row(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Row(
      children: [
        // ppO2 at selected point
        if (selectedPpO2 != null)
          Expanded(
            child: _buildCompactMetric(
              context,
              value: '${selectedPpO2!.toStringAsFixed(2)} bar',
              label: context.l10n.diveLog_legend_label_ppO2,
              textTheme: textTheme,
              colorScheme: colorScheme,
            ),
          ),

        // Max ppO2
        Expanded(
          child: _buildCompactMetric(
            context,
            value: exposure.maxPpO2Formatted,
            label: context.l10n.diveLog_o2tox_label_maxPpO2,
            textTheme: textTheme,
            colorScheme: colorScheme,
            valueColor: _getPpO2Color(colorScheme),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactMetric(
    BuildContext context, {
    required String value,
    required String label,
    required TextTheme textTheme,
    required ColorScheme colorScheme,
    Color? valueColor,
  }) {
    return Semantics(
      label: '$label: $value',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          children: [
            Text(
              value,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: valueColor,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: colorScheme.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Color _getOtuLimitColor(double percent, ColorScheme colorScheme) {
    if (percent >= 100) return colorScheme.error;
    if (percent >= 80) return Colors.orange;
    if (percent >= 50) return Colors.amber;
    return Colors.green;
  }

  Widget _buildTimeAboveThresholds(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final parts = <InlineSpan>[];

    if (exposure.timeAboveWarning > 0) {
      parts.add(
        TextSpan(
          text:
              '${context.l10n.diveLog_o2tox_label_timeAboveLimit(formatRoundedForInput(exposure.warningThreshold, 1))}: '
              '${_formatDuration(context.l10n, exposure.timeAboveWarning)}',
          style: textTheme.labelSmall?.copyWith(color: Colors.orange),
        ),
      );
    }

    if (exposure.timeAboveCritical > 0) {
      if (parts.isNotEmpty) {
        parts.add(TextSpan(text: '  ', style: textTheme.labelSmall));
      }
      parts.add(
        TextSpan(
          text:
              '${context.l10n.diveLog_o2tox_label_timeAboveLimit(formatRoundedForInput(exposure.criticalThreshold, 1))}: '
              '${_formatDuration(context.l10n, exposure.timeAboveCritical)}',
          style: textTheme.labelSmall?.copyWith(color: colorScheme.error),
        ),
      );
    }

    return Text.rich(TextSpan(children: parts));
  }

  Color _getPpO2Color(ColorScheme colorScheme) {
    if (exposure.ppO2Critical) return colorScheme.error;
    if (exposure.ppO2Warning) return Colors.orange;
    return colorScheme.onSurfaceVariant;
  }

  String _formatDuration(AppLocalizations l10n, int seconds) {
    if (seconds < 60) return l10n.formatter_duration_seconds('$seconds');
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    if (secs == 0) return l10n.formatter_duration_minutes('$minutes');
    return l10n.formatter_duration_minutesSeconds('$minutes', '$secs');
  }
}

/// Compact version of O2 toxicity display for inline use.
class O2ToxicityBadge extends StatelessWidget {
  final O2Exposure exposure;

  const O2ToxicityBadge({super.key, required this.exposure});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    Color getBadgeColor() {
      if (exposure.cnsCritical) return colorScheme.error;
      if (exposure.cnsWarning) return Colors.orange;
      return Colors.green;
    }

    return Semantics(
      label: context.l10n.diveLog_o2tox_semantics_cnsBadge(
        exposure.cnsFormatted,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: getBadgeColor().withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: getBadgeColor()),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.air, size: 14, color: getBadgeColor()),
            ),
            const SizedBox(width: 4),
            Text(
              context.l10n.diveLog_o2tox_cnsBadgeLabel(exposure.cnsFormatted),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: getBadgeColor(),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
