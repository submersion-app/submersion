import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';

/// A chip per course on a day of a trip (issue #5913); a tap opens it.
class DayCourseChips extends StatelessWidget {
  const DayCourseChips({super.key, required this.courses});

  /// The courses on the day, chosen or dived.
  final List<TripCourse> courses;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Spacing.s6,
    runSpacing: Spacing.s4,
    children: [
      for (final c in courses)
        ActionChip(
          key: Key('day-course-${c.course.id}'),
          avatar: const Icon(Icons.school_outlined),
          label: Text(c.course.name, overflow: TextOverflow.ellipsis),
          visualDensity: VisualDensity.compact,
          onPressed: () => context.push('/courses/${c.course.id}'),
        ),
    ],
  );
}
