import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/backup/domain/backup_calendar_days.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_month.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// The backup history as a month calendar (issue #5398): opens on the
/// newest backup day and lists the selected day's backups through
/// [rowBuilder], the same rows the list view shows.
class BackupCalendarView extends StatefulWidget {
  /// Every backup; must not be empty.
  final List<BackupRecord> history;
  final Widget Function(BackupRecord record) rowBuilder;

  const BackupCalendarView({
    super.key,
    required this.history,
    required this.rowBuilder,
  });

  @override
  State<BackupCalendarView> createState() => _BackupCalendarViewState();
}

class _BackupCalendarViewState extends State<BackupCalendarView> {
  late Map<DateTime, BackupDay> _days;
  DateTime? _selected;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _reconcile();
  }

  @override
  void didUpdateWidget(BackupCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.history, widget.history)) _reconcile();
  }

  /// Regroups the history and keeps the selection on a day that still has
  /// a backup: a delete or restore reloads the history under it. The month
  /// follows the new selection only when the old one was on screen, so a
  /// diver who paged away keeps their place.
  void _reconcile() {
    _days = groupBackupsByDay(widget.history);
    final selected = _selected;
    if (selected == null || !_days.containsKey(selected)) {
      final inMonth = selected == null
          ? null
          : newestBackupDay(_days, inMonth: _month);
      final next = inMonth ?? newestBackupDay(_days);
      _selected = next;
      final wasShown = selected == null || monthOf(selected) == _month;
      if (next != null && wasShown) _month = monthOf(next);
    }
    final bounds = backupMonthBounds(_days);
    if (bounds != null) {
      if (_month.isBefore(bounds.first)) _month = bounds.first;
      if (_month.isAfter(bounds.last)) _month = bounds.last;
    }
  }

  void _page(int delta) =>
      setState(() => _month = DateTime(_month.year, _month.month + delta));

  @override
  Widget build(BuildContext context) {
    final bounds = backupMonthBounds(_days);
    final month = BackupCalendarMonth(
      month: _month,
      days: _days,
      selected: _selected,
      onSelect: (day) => setState(() => _selected = day),
      onPrevious: bounds == null || !_month.isAfter(bounds.first)
          ? null
          : () => _page(-1),
      onNext: bounds == null || !_month.isBefore(bounds.last)
          ? null
          : () => _page(1),
    );
    final selected = _selected;
    final shown =
        selected != null &&
            selected.year == _month.year &&
            selected.month == _month.month
        ? _days[selected]
        : null;
    final dayList = shown == null
        ? const SizedBox.shrink()
        : _DayList(day: shown, rowBuilder: widget.rowBuilder);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= ResponsiveBreakpoints.desktop) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                month,
                const SizedBox(width: Spacing.s24),
                Expanded(child: dayList),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: month),
              const SizedBox(height: Spacing.s12),
              dayList,
            ],
          );
        },
      ),
    );
  }
}

class _DayList extends ConsumerWidget {
  final BackupDay day;
  final Widget Function(BackupRecord record) rowBuilder;

  const _DayList({required this.day, required this.rowBuilder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
          child: Text(
            context.l10n.backup_calendar_dayHeading(
              units.formatDate(day.date),
              day.count,
            ),
            style: theme.textTheme.titleSmall,
          ),
        ),
        for (final record in day.records) rowBuilder(record),
      ],
    );
  }
}
