import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_course_day_text.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What a trip says under a course's name (issue #5913): its agency and its
/// days there, then why it is on the trip when the diver did not put it
/// there: a side trip has it, or only their dives do.
class TripCourseDetails extends ConsumerWidget {
  const TripCourseDetails({
    super.key,
    required this.tripId,
    required this.course,
    required this.span,
    required this.dated,
  });

  final String tripId;
  final TripCourse course;
  final DaySpan? span;

  /// Whether the trip has dates; without them its days are not named.
  final bool dated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final l10n = context.l10n;
    final sideTripId = course.sideTripId;
    final sideTrip = sideTripId == null
        ? null
        : (ref.watch(sideTripsProvider(tripId)).value ?? const [])
              .where((t) => t.id == sideTripId)
              .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            context.certificationCatalog
                .agency(course.course.agency)
                .localizedName(l10n),
            ?tripCourseDayText(l10n, course.days, span, dated: dated),
          ].join(' · '),
        ),
        if (sideTrip != null) Text(l10n.trips_courses_sideTrip(sideTrip.name)),
        if (course.fromDivesOnly) Text(l10n.trips_courses_fromDives),
      ],
    );
  }
}
