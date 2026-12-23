import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/widgets/course_trips_builder.dart';
import 'package:submersion/features/trips/presentation/providers/trip_course_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The Trips card of the course page (issue #5913): each trip the course is
/// taken on with its days there, a tap opening it. Draws nothing, its gaps
/// included, while there are none and the card is not open.
class CourseTripsCard extends StatelessWidget {
  const CourseTripsCard({
    super.key,
    required this.course,
    required this.session,
    required this.showsWhileEmpty,
    required this.frame,
  });

  final Course course;

  /// The page's sitting, or null while it is locked.
  final EditSession<Course>? session;

  /// Whether the card is open, or brought in from the strip.
  final bool showsWhileEmpty;

  /// Puts the card in its editing frame.
  final Widget Function(Widget card) frame;

  static const cardKey = Key('course-trips-card');

  @override
  Widget build(BuildContext context) => CourseTripsBuilder(
    courseId: course.id,
    session: session,
    builder: (context, trips) => trips.isEmpty && !showsWhileEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s16),
            child: frame(_card(context, trips)),
          ),
  );

  Widget _card(BuildContext context, List<CourseTrip> trips) {
    final theme = Theme.of(context);
    final title = context.l10n.nav_trips;
    return Card(
      key: cardKey,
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
                  Icon(
                    Icons.flight_takeoff,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: Spacing.s8),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  RecordCardPencil(cardTitle: title),
                ],
              ),
            ),
            for (final entry in trips)
              ListTile(
                key: Key('course-trip-${entry.trip.id}'),
                title: Text(entry.trip.name),
                subtitle: CourseTripDetails(entry: entry),
                trailing: Icon(
                  Icons.chevron_right,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onTap: () => context.push('/trips/${entry.trip.id}'),
              ),
          ],
        ),
      ),
    );
  }
}
