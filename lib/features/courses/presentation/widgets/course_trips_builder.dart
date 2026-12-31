import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/editing/course_trips_sitting.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_course_day_text.dart';
import 'package:submersion/features/trips/presentation/providers/trip_course_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The trips [session]'s course shows with the links it holds, or with the
/// stored ones until its own are read. Null while neither has been.
List<CourseTrip>? courseTripsInSitting(
  T Function<T>(ProviderListenable<T> provider) read,
  EditSession<Course> session,
) {
  final inputs = read(courseTripInputsProvider(session.stored.id)).value;
  if (inputs == null) return null;
  return courseTripsOf(
    trips: inputs.trips,
    links:
        courseTripLinks(read(tripCourseRepositoryProvider)).current(session) ??
        inputs.links,
    dives: inputs.dives,
  );
}

/// Rebuilds with the trips a course is on (issue #5913): what [session]
/// holds while the course page is unlocked, what is stored otherwise. None
/// until they are read.
class CourseTripsBuilder extends ConsumerWidget {
  const CourseTripsBuilder({
    super.key,
    required this.courseId,
    required this.session,
    required this.builder,
  });

  final String courseId;
  final EditSession<Course>? session;
  final Widget Function(BuildContext context, List<CourseTrip> trips) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = this.session;
    // The same widgets locked and unlocked, as on the trip page.
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (session != null)
          courseTripLinks(
            ref.read(tripCourseRepositoryProvider),
          ).changes(session),
      ]),
      builder: (context, _) => Consumer(
        builder: (context, ref, _) => builder(
          context,
          (session == null
                  ? ref.watch(courseTripsProvider(courseId)).value
                  : courseTripsInSitting(ref.watch, session)) ??
              const [],
        ),
      ),
    );
  }
}

/// What a course says under a trip's name (issue #5913): the trip's dates,
/// then the course's days there, and whether only its dives put it there.
class CourseTripDetails extends ConsumerWidget {
  const CourseTripDetails({super.key, required this.entry});

  final CourseTrip entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final trip = entry.trip;
    final units = ref.watch(unitFormatterProvider);
    final days = tripCourseDayText(
      l10n,
      entry.days,
      ref.watch(tripDaySpanProvider(trip.id)).value,
      dated: trip.hasDates,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trip.hasDates
              ? units.formatDateRange(trip.startDate, trip.endDate, l10n: l10n)
              : l10n.trips_list_datesNotSet,
        ),
        if (days != null) Text(days),
        if (entry.link == null) Text(l10n.trips_courses_fromDives),
      ],
    );
  }
}
