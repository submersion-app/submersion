import 'package:flutter/material.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_stat_sample_value.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_stat_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One stat of a compact dive card: its field, the formatted value, and
/// whether the dive has one (a missing value is drawn dimmed).
class CompactDiveStat {
  final DiveField field;
  final String text;
  final bool hasValue;

  const CompactDiveStat({
    required this.field,
    required this.text,
    required this.hasValue,
  });
}

/// Tells the list above how many of its [CompactDiveStatLine.optionalStats] a
/// row shows, once the row is laid out and whenever that changes. A list only
/// has to load the values of stats that are on screen.
class CompactOptionalStatsShown extends Notification {
  final int count;

  const CompactOptionalStatsShown(this.count);
}

/// Line 2 of a compact dive card: the stats, then the dive-type badges at
/// the end.
///
/// The badges' "+N" width is reserved first and the stats ellipsize only
/// when what is left cannot hold them, as on the detailed card, so a narrow
/// card (the chevron has its own column since #4639) never overflows.
///
/// [optionalStats] only use width that is free (issue #6240): the line stays
/// one line high, and the last of them goes first. How many fit is worked
/// out from sample values, never from this dive's, so all rows of a list,
/// which share one width, show the same number.
class CompactDiveStatLine extends StatefulWidget {
  /// Always shown.
  final List<CompactDiveStat> stats;

  /// Shown after [stats] as far as there is room, in this order.
  final List<CompactDiveStat> optionalStats;

  final List<String> diveTypeLabels;
  final UnitFormatter units;
  final Color accentColor;

  /// For a stat without a value.
  final Color dimColor;

  const CompactDiveStatLine({
    super.key,
    required this.stats,
    this.optionalStats = const [],
    required this.diveTypeLabels,
    required this.units,
    required this.accentColor,
    required this.dimColor,
  });

  @override
  State<CompactDiveStatLine> createState() => _CompactDiveStatLineState();
}

class _CompactDiveStatLineState extends State<CompactDiveStatLine> {
  /// Null until the first layout, so a new row always reports: the list may
  /// still hold the count of rows that are gone.
  int? _reported;

  /// Runs during layout, so the notification waits for the frame's end.
  void _reportShown(int count) {
    if (count == _reported) return;
    _reported = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) CompactOptionalStatsShown(count).dispatch(context);
    });
  }

  static const double _iconSize = 13;
  static const double _iconGap = 4;
  static const double _statGap = 14;
  static const double _badgeGap = 8;

  /// The badge width set aside when counting the optional stats: "+2",
  /// whatever types this dive has, so the count is the same on every row.
  static const List<String> _sampleBadges = ['', ''];

  /// The text a stat shows: the value beside its icon, or the field's short
  /// label and the value when the field has no icon.
  String _slotText(BuildContext context, DiveField field, String value) =>
      field.icon != null
      ? value
      : '${field.localizedShortLabel(context.l10n)}: $value';

  /// The width a stat takes at its natural size.
  double _naturalWidth(
    BuildContext context,
    DiveField field,
    String value,
    TextStyle? style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: _slotText(context, field, value), style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // Rounded up so a slot measured to fit is never ellipsized by a
    // sub-pixel difference from the Text's own layout.
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return field.icon == null ? width : _iconSize + _iconGap + width;
  }

  double _badgeReserve(BuildContext context, List<String> labels) =>
      labels.isEmpty
      ? 0
      : _badgeGap + DiveTypeBadgeRow.minWidthOf(context, labels, dense: true);

  /// The [optionalStats] a line [maxWidth] wide has room for.
  List<CompactDiveStat> _fittingOptionalStats(
    BuildContext context,
    double maxWidth,
    TextStyle? style,
  ) {
    if (widget.optionalStats.isEmpty) return const [];
    double sampleWidth(CompactDiveStat stat) => _naturalWidth(
      context,
      stat.field,
      stat.field.formatValue(compactStatSampleValue(stat.field), widget.units),
      style,
    );

    var used = _badgeReserve(context, _sampleBadges);
    for (final (index, stat) in widget.stats.indexed) {
      used += (index == 0 ? 0 : _statGap) + sampleWidth(stat);
    }
    final fitting = <CompactDiveStat>[];
    for (final stat in widget.optionalStats) {
      used += _statGap + sampleWidth(stat);
      if (used > maxWidth) break;
      fitting.add(stat);
    }
    return fitting;
  }

  @override
  Widget build(BuildContext context) {
    final CompactDiveStatLine(:stats, :diveTypeLabels) = widget;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final optional = _fittingOptionalStats(context, maxWidth, style);
        _reportShown(optional.length);
        final shown = [...stats, ...optional];
        final naturals = [
          for (final stat in shown)
            _naturalWidth(context, stat.field, stat.text, style),
        ];
        final widths = maxWidth.isFinite
            ? DiveCardStatRow.fairShareWidths(
                naturals,
                maxWidth -
                    _statGap * (shown.length - 1) -
                    _badgeReserve(context, diveTypeLabels),
              )
            : naturals;
        return Row(
          children: [
            for (final (index, stat) in shown.indexed) ...[
              if (index > 0) const SizedBox(width: _statGap),
              ExcludeSemantics(
                child: _buildStat(
                  context,
                  stat,
                  style,
                  widths[index],
                  // Text in another script can stand taller than the values
                  // beside it; an optional stat may not raise the row.
                  fixedHeight: index >= stats.length,
                ),
              ),
            ],
            if (diveTypeLabels.isNotEmpty) ...[
              const SizedBox(width: _badgeGap),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: DiveTypeBadgeRow(labels: diveTypeLabels, dense: true),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// [stat] as icon and value or label and value, [width] wide. A slot
  /// narrower than its icon and gap drops the icon.
  Widget _buildStat(
    BuildContext context,
    CompactDiveStat stat,
    TextStyle? style,
    double width, {
    required bool fixedHeight,
  }) {
    final color = stat.hasValue ? widget.accentColor : widget.dimColor;
    final text = Text(
      _slotText(context, stat.field, stat.text),
      style: style?.copyWith(color: color),
      strutStyle: fixedHeight && style != null
          ? StrutStyle.fromTextStyle(style, forceStrutHeight: true)
          : null,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      maxLines: 1,
    );
    final icon = stat.field.icon;
    return SizedBox(
      width: width,
      child: icon == null || width < _iconSize + _iconGap
          ? text
          : Row(
              children: [
                Icon(icon, size: _iconSize, color: color),
                const SizedBox(width: _iconGap),
                Flexible(child: text),
              ],
            ),
    );
  }
}
