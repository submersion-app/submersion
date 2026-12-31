import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/presentation/localizations/week_start_material_localizations.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/backup/domain/backup_calendar_days.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One month of the backup calendar (issue #5398): a day with a backup is
/// filled, shows how many when there are 2 or more, and a pin when it holds
/// a pinned backup. Only backup days can be tapped.
class BackupCalendarMonth extends ConsumerWidget {
  /// The first of the month shown.
  final DateTime month;

  /// Every day with a backup, from [groupBackupsByDay].
  final Map<DateTime, BackupDay> days;

  final DateTime? selected;
  final ValueChanged<DateTime> onSelect;

  /// Null disables the arrow, as at the oldest or newest backup month.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// The widest a day cell grows. Off the spacing scale on purpose: it sizes
  /// a cell, not a gap, and keeps the month compact on a desktop window.
  static const double maxCellExtent = 56;

  /// The most a day cell's text grows with the diver's text size. A cell is
  /// a fixed square holding the day number, a count and a pin, which overlap
  /// past this.
  static const double maxCellTextScale = 1.3;

  /// Identifies a day's cell, for tests.
  static Key dayKey(DateTime day) =>
      ValueKey('backup-calendar-day-${day.year}-${day.month}-${day.day}');

  /// Identifies the weekday header of [column] (0 = first day of the week).
  static Key weekdayKey(int column) =>
      ValueKey('backup-calendar-weekday-$column');

  const BackupCalendarMonth({
    super.key,
    required this.month,
    required this.days,
    required this.selected,
    required this.onSelect,
    this.onPrevious,
    this.onNext,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Dates follow the diver's date format preference (#1512).
    final units = ref.watch(unitFormatterProvider);
    final locale = Localizations.localeOf(context).toString();
    final firstWeekday = firstWeekdayOf(context);
    final weekdays = weekdaysFrom(firstWeekday);
    final firstOfMonth = DateTime(month.year, month.month);
    final leading = (firstOfMonth.weekday - firstWeekday + 7) % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((leading + daysInMonth) / 7).ceil();

    Widget cellAt(int index) {
      final dayNumber = index - leading + 1;
      if (dayNumber < 1 || dayNumber > daysInMonth) return const SizedBox();
      final date = DateTime(month.year, month.month, dayNumber);
      return MediaQuery.withClampedTextScaling(
        maxScaleFactor: maxCellTextScale,
        child: _DayCell(
          key: dayKey(date),
          date: date,
          dateLabel: units.formatDate(date),
          day: days[date],
          selected: date == selected,
          onTap: () => onSelect(date),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxCellExtent * 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                tooltip: l10n.backup_calendar_previousMonth,
                onPressed: onPrevious,
              ),
              Expanded(
                // Announced when the arrows change it.
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    units.formatMonthYear(firstOfMonth),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                tooltip: l10n.backup_calendar_nextMonth,
                onPressed: onNext,
              ),
            ],
          ),
          const SizedBox(height: Spacing.s4),
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      key: weekdayKey(i),
                      child: Text(
                        DateFormat.EEEEE(
                          locale,
                        ).format(dateOnWeekday(weekdays[i])),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Spacing.s4),
          for (var row = 0; row < rows; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Padding(
                        padding: const EdgeInsets.all(Spacing.s2),
                        child: cellAt(row * 7 + col),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  final DateTime date;

  /// [date] in the diver's date format, for the screen reader label.
  final String dateLabel;
  final BackupDay? day;
  final bool selected;
  final VoidCallback onTap;

  const _DayCell({
    super.key,
    required this.date,
    required this.dateLabel,
    required this.day,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final day = this.day;
    final number = '${date.day}';
    if (day == null) {
      // Not a screen reader stop: it holds nothing and cannot be tapped,
      // and a backup day's label carries the full date.
      return ExcludeSemantics(
        child: Center(
          child: Text(
            number,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final fill = selected ? scheme.primary : scheme.primaryContainer;
    final ink = foregroundOn(scheme, fill);
    final small = theme.textTheme.labelSmall?.copyWith(color: ink);
    final l10n = context.l10n;
    final dayLabel = l10n.backup_calendar_dayLabel(dateLabel, day.count);
    // A whole template, so each locale keeps its own separator.
    final label = day.hasPinned
        ? l10n.backup_calendar_dayLabelPinned(dayLabel)
        : dayLabel;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(Radii.r8),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.r8),
          onTap: onTap,
          child: Stack(
            children: [
              Center(
                child: Text(
                  number,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: ink,
                    fontWeight: selected ? FontWeight.bold : null,
                  ),
                ),
              ),
              if (day.count >= 2)
                PositionedDirectional(
                  end: Spacing.s4,
                  bottom: Spacing.s2,
                  child: Text(
                    day.count > 9 ? '9+' : '${day.count}',
                    style: small,
                  ),
                ),
              if (day.hasPinned)
                PositionedDirectional(
                  start: Spacing.s4,
                  top: Spacing.s4,
                  child: Icon(
                    Icons.push_pin,
                    size: small?.fontSize,
                    color: ink,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
