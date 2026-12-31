import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/widgets/courses/trip_course_details.dart';
import 'package:submersion/features/trips/presentation/widgets/courses/trip_courses_builder.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The Courses card of the trip's Overview (issue #5913): each course taken
/// on the trip with its days, a tap opening it. Draws nothing, its gap
/// included, while the trip has none and the card is not open.
class TripCoursesCard extends StatelessWidget {
  const TripCoursesCard({super.key, required this.trip});

  /// The trip as the page shows it.
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final slots = TripCardSlotsScope.maybeOf(context);
    return TripCoursesBuilder(
      tripId: trip.id,
      builder: (context, courses, span) {
        if (courses.isEmpty &&
            !(slots?.showsWhileEmpty(TripCardId.courses) ?? false)) {
          return const SizedBox.shrink();
        }
        final card = _card(context, courses, span);
        return Padding(
          // The card keeps its own margin of 4, so 12 at the sides puts it on
          // the Overview's 16 edge, as the Documents card is (issue #5909).
          padding: const EdgeInsets.fromLTRB(
            Spacing.s12,
            Spacing.s16,
            Spacing.s12,
            0,
          ),
          child: slots?.frame(TripCardId.courses, card) ?? card,
        );
      },
    );
  }

  Widget _card(BuildContext context, List<TripCourse> courses, DaySpan? span) {
    final theme = Theme.of(context);
    final title = context.l10n.nav_courses;
    return Card(
      key: const Key('trip-courses-card'),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(top: Spacing.s16, bottom: Spacing.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  RecordCardPencil(cardTitle: title),
                ],
              ),
            ),
            for (final course in courses)
              ListTile(
                key: Key('trip-course-${course.course.id}'),
                leading: Icon(
                  Icons.school_outlined,
                  color: theme.colorScheme.primary,
                ),
                title: Text(course.course.name),
                subtitle: TripCourseDetails(
                  tripId: trip.id,
                  course: course,
                  span: span,
                  dated: trip.hasDates,
                ),
                onTap: () => context.push('/courses/${course.course.id}'),
              ),
          ],
        ),
      ),
    );
  }
}
