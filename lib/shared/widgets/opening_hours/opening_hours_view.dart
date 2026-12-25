import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/opening_status.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/site_time_zone.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_schedule_editor.dart'
    show monthDayLabel;
import 'package:submersion/shared/widgets/opening_hours/opening_hours_summary.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A place's opening hours, as a dive site's card (issue #5073) and a dive
/// center's section (#4667) show them under their own titles: whether it is
/// open now, on the place's own clock, then each schedule's week and the
/// note.
class OpeningHoursView extends ConsumerStatefulWidget {
  const OpeningHoursView({
    super.key,
    required this.hours,
    this.latitude,
    this.longitude,
    this.showsNow = true,
    this.now,
  });

  final OpeningHours hours;

  /// Where the place is, for its clock; the device's clock stands in when
  /// either is null.
  final double? latitude;
  final double? longitude;

  /// Whether to say if it is open now and mark today. Off for a place that
  /// has shut for good, whose week is only a record: one that was always open
  /// then shows that as its week, not as "Open 24/7".
  final bool showsNow;

  /// The current instant; a seam for tests.
  final DateTime Function()? now;

  @override
  ConsumerState<OpeningHoursView> createState() => _OpeningHoursViewState();
}

class _OpeningHoursViewState extends ConsumerState<OpeningHoursView> {
  /// The week of a place open around the clock, as rows.
  static final _roundTheClock = OpeningSchedule(
    days: {
      for (var d = DateTime.monday; d <= DateTime.sunday; d++)
        d: const DayHours.open24h(),
    },
  );

  Timer? _tick;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Timers stand still while the app is suspended.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _scheduleTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    _scheduleTick();
  }

  /// Reads the clock again as each minute starts: hours open, close and
  /// change day on a whole minute, so the status turns on time, across a
  /// clock change too.
  void _scheduleTick() {
    _tick?.cancel();
    final now = _now();
    _tick = Timer(
      const Duration(minutes: 1) -
          Duration(
            seconds: now.second,
            milliseconds: now.millisecond,
            microseconds: now.microsecond,
          ),
      _refresh,
    );
  }

  /// The place's own clock at this moment.
  DateTime _wallClock() {
    final instant = _now();
    final lat = widget.latitude, lng = widget.longitude;
    if (lat == null || lng == null) return instant.toLocal();
    return SiteTimeZone.wallClockFromInstant(instant.toUtc(), lat, lng);
  }

  @override
  Widget build(BuildContext context) {
    final OpeningHoursView(:hours, :showsNow) = widget;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final wallClock = _wallClock();
    final note = hours.note?.trim();

    String time(int minutes) =>
        units.formatMinutesOfDay(minutes % minutesPerDay);
    String at(DateTime moment) {
      final clock = time(moment.hour * 60 + moment.minute);
      final sameDay =
          moment.year == wallClock.year &&
          moment.month == wallClock.month &&
          moment.day == wallClock.day;
      if (sameDay) return clock;
      // A week or so ahead, a weekday alone reads as this one: name the
      // date instead.
      final daysAhead = DateTime.utc(moment.year, moment.month, moment.day)
          .difference(
            DateTime.utc(wallClock.year, wallClock.month, wallClock.day),
          )
          .inDays;
      return daysAhead >= 6
          ? '${monthDayLabel(units, MonthDay.of(moment))} $clock'
          : '${weekdayName(context, moment.weekday, short: true)} $clock';
    }

    final status = hours.alwaysOpen || !showsNow
        ? null
        : openingStatusAt(hours, wallClock);
    final statusText = switch (status) {
      null || OpeningUnknown() => null,
      OpenNow(:final closesAt) =>
        closesAt == null
            ? l10n.diveSites_hours_openNoClose
            : l10n.diveSites_hours_openUntil(at(closesAt)),
      ClosedNow(:final nextOpen, :final outOfSeason) =>
        nextOpen == null
            ? l10n.diveSites_hours_closedNow
            : outOfSeason
            ? l10n.diveSites_hours_closedForSeason(
                monthDayLabel(units, MonthDay.of(nextOpen)),
              )
            : l10n.diveSites_hours_closedOpensAt(at(nextOpen)),
    };

    String dayHours(DayHours day) => switch (day.kind) {
      DayHoursKind.closed => l10n.diveSites_hours_closed,
      DayHoursKind.open24h => l10n.diveSites_hours_open24h,
      DayHoursKind.ranges =>
        day.ranges
            .map((r) => '${time(r.opensAt)}–${time(r.closesAt)}')
            .join(', '),
    };

    final weekOrder = localeWeekdays(context);
    final schedules = hours.alwaysOpen
        ? [_roundTheClock]
        : schedulesInDisplayOrder(hours, wallClock);
    final current = scheduleOn(hours, wallClock);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    String? heading(OpeningSchedule schedule) {
      final name = schedule.name?.trim();
      final season = schedule.season;
      final dates = season == null
          ? null
          : l10n.diveSites_hours_span(
              monthDayLabel(units, season.start),
              monthDayLabel(units, season.end),
            );
      if (name != null && name.isNotEmpty && dates != null) {
        return l10n.diveSites_hours_namedSeason(name, dates);
      }
      return (name != null && name.isNotEmpty) ? name : dates;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (statusText != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.s8),
            child: Text(
              statusText,
              key: const ValueKey('opening_hours_status'),
              style: theme.textTheme.titleSmall?.copyWith(
                color: status is OpenNow
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (hours.alwaysOpen && showsNow)
          Text(l10n.diveSites_hours_alwaysOpen)
        else
          for (final schedule in schedules) ...[
            if (heading(schedule) case final title?)
              Padding(
                padding: const EdgeInsets.only(
                  top: Spacing.s6,
                  bottom: Spacing.s2,
                ),
                child: Text(
                  title,
                  key: const ValueKey('opening_hours_heading'),
                  style: secondary,
                ),
              ),
            for (final group in groupDays(schedule, weekOrder: weekOrder))
              _DayGroupRow(
                days: group.weekdays.length == 1
                    ? weekdayName(context, group.weekdays.single, short: true)
                    : l10n.diveSites_hours_span(
                        weekdayName(context, group.weekdays.first, short: true),
                        weekdayName(context, group.weekdays.last, short: true),
                      ),
                hours: dayHours(group.hours),
                today:
                    showsNow &&
                    identical(schedule, current) &&
                    group.weekdays.contains(wallClock.weekday),
              ),
          ],
        if (note != null && note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s8),
            child: Text(note, style: secondary),
          ),
      ],
    );
  }
}

class _DayGroupRow extends StatelessWidget {
  const _DayGroupRow({
    required this.days,
    required this.hours,
    required this.today,
  });

  final String days;
  final String hours;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontWeight: today ? FontWeight.bold : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(days, style: style)),
          const SizedBox(width: Spacing.s12),
          Expanded(
            flex: 3,
            child: Text(hours, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}
