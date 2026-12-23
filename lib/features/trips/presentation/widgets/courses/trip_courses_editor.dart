import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/presentation/widgets/course_picker.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/presentation/editing/trip_courses_sitting.dart';
import 'package:submersion/features/trips/presentation/widgets/courses/trip_course_details.dart';
import 'package:submersion/features/trips/presentation/widgets/courses/trip_courses_builder.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _uuid = Uuid();

/// The Courses card open (issue #5913): each course with a chip per day of
/// the trip, and Add course, which opens the course checklist. A day with a
/// dive logged for the course is on and stays on. A course there only
/// through its dives has the chips too, and a day chosen for it puts it on
/// the trip. One on a side trip is listed and not changed here.
class TripCoursesEditor extends ConsumerStatefulWidget {
  const TripCoursesEditor({super.key, required this.session});

  final EditSession<Trip> session;

  @override
  ConsumerState<TripCoursesEditor> createState() => _TripCoursesEditorState();
}

class _TripCoursesEditorState extends ConsumerState<TripCoursesEditor> {
  late final _list = tripCoursesList(ref.read);

  /// The courses in the order they were first drawn. The card orders them by
  /// first day; while it is open they stay put, or choosing a day would move
  /// its course from under the finger reaching for the next.
  final List<String> _order = [];

  EditSession<Trip> get _session => widget.session;

  List<TripCourse> _inOrder(List<TripCourse> courses) {
    for (final c in courses) {
      if (!_order.contains(c.course.id)) _order.add(c.course.id);
    }
    final byId = {for (final c in courses) c.course.id: c};
    return [for (final id in _order) ?byId[id]];
  }

  @override
  void initState() {
    super.initState();
    _list.load(_session);
  }

  void _set(List<TripCourseLink> Function(List<TripCourseLink> links) change) {
    final links = _list.current(_session);
    if (links != null) _list.set(_session, change(links));
  }

  /// Opens the checklist on the trip's own courses. Every tick is worked out
  /// from the list as the sheet found it, so a course unticked and ticked
  /// again keeps its days.
  Future<void> _add() async {
    final before = _list.current(_session);
    if (before == null) return;
    await showCourseMultiPickerSheet(
      context,
      selectedCourseIds: [for (final l in before) l.courseId],
      onChanged: (ids) => _list.set(
        _session,
        withCoursesSet(
          before,
          ids,
          tripId: _session.stored.id,
          newId: _uuid.v4,
          now: clock.now(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TripCoursesBuilder(
    tripId: _session.stored.id,
    builder: (context, courses, span) {
      final l10n = context.l10n;
      if (_list.current(_session) == null) {
        if (!_list.failed(_session)) {
          return const Padding(
            padding: EdgeInsets.all(Spacing.s16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          );
        }
        return Row(
          children: [
            Expanded(child: Text(l10n.trips_courses_errorLoading)),
            TextButton(
              onPressed: () => _list.load(_session),
              child: Text(l10n.common_action_retry),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final course in _inOrder(courses))
            _course(context, course, span),
          TextButton.icon(
            key: const Key('trip-courses-add'),
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text(l10n.trips_courses_add),
          ),
        ],
      );
    },
  );

  Widget _course(BuildContext context, TripCourse course, DaySpan? span) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final id = course.course.id;
    final dated = _session.working.hasDates;
    final link = course.link;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(course.course.name, style: theme.textTheme.bodyLarge),
                    DefaultTextStyle.merge(
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      child: TripCourseDetails(
                        tripId: _session.stored.id,
                        course: course,
                        span: span,
                        dated: dated,
                      ),
                    ),
                  ],
                ),
              ),
              if (link != null)
                IconButton(
                  key: Key('trip-course-remove-$id'),
                  icon: const Icon(Icons.close),
                  tooltip: l10n.common_action_removeNamed(course.course.name),
                  onPressed: () => _set(
                    (links) => [
                      for (final l in links)
                        if (l.courseId != id) l,
                    ],
                  ),
                ),
            ],
          ),
          if ((link != null || course.sideTripId == null) &&
              dated &&
              span != null)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.s4),
              child: _days(course, span),
            ),
        ],
      ),
    );
  }

  Widget _days(TripCourse course, DaySpan span) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final working = _session.working;
    final start = working.startDate, end = working.endDate;
    if (start == null || end == null) return const SizedBox.shrink();
    final offered = offeredCourseDays(
      span,
      dates: (start: start, end: end),
      days: course.days,
    );
    return Wrap(
      spacing: Spacing.s6,
      runSpacing: Spacing.s4,
      children: [
        for (final day in offered)
          _day(
            l10n,
            units.formatMonthDay(day),
            course,
            // Counted from the span's start, as the itinerary counts.
            calendarDaysBetween(span.start, day) + 1,
            day,
          ),
      ],
    );
  }

  Widget _day(
    AppLocalizations l10n,
    String date,
    TripCourse course,
    int number,
    DateTime day,
  ) {
    final id = course.course.id;
    final dived = course.diveDays.contains(day);
    return FilterChip(
      key: Key('trip-course-day-$id-$number'),
      label: Text(
        '$number · $date',
        semanticsLabel: '${l10n.trips_story_dayLabel(number)}, $date',
      ),
      tooltip: dived ? l10n.trips_courses_loggedDay : null,
      selected: dived || (course.link?.days.contains(day) ?? false),
      onSelected: dived
          ? null
          : (on) => _set(
              (links) => withCourseDay(
                links,
                id,
                day,
                on: on,
                tripId: _session.stored.id,
                newId: _uuid.v4,
                now: clock.now(),
              ),
            ),
    );
  }
}
