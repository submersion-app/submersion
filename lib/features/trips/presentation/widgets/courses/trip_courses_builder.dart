import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/domain/services/trip_story_builder.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_courses_sitting.dart';
import 'package:submersion/features/trips/presentation/editing/trip_itinerary_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/liveaboard_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_course_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// Reads a provider: a ref's `read` or `watch`, or a container's `read`.
typedef ProviderRead = T Function<T>(ProviderListenable<T> provider);

/// The sitting's list of a trip's courses, over the app's repository and
/// active diver.
SittingList<Trip, TripCourseLink> tripCoursesList(ProviderRead read) =>
    tripCourseLinks(
      repository: read(tripCourseRepositoryProvider),
      viewer: () => read(validatedCurrentDiverIdProvider.future),
    );

/// The courses [session]'s trip shows with the links it holds, or with the
/// stored ones until its own are read. Null while neither has been.
List<TripCourse>? tripCoursesInSitting(
  ProviderRead read,
  EditSession<Trip> session,
) {
  final tripId = session.stored.id;
  final inputs = read(tripCourseInputsProvider(tripId)).value;
  if (inputs == null) return null;
  return tripCoursesWith(
    tripId,
    inputs,
    own: tripCoursesList(read).current(session),
  );
}

/// Rebuilds with a trip's courses (issue #5913) and the days its pages show:
/// what the sitting holds while the trip page is unlocked, what is stored
/// otherwise. No courses until they are read.
class TripCoursesBuilder extends ConsumerWidget {
  const TripCoursesBuilder({
    super.key,
    required this.tripId,
    required this.builder,
  });

  final String tripId;
  final Widget Function(
    BuildContext context,
    List<TripCourse> courses,
    DaySpan? span,
  )
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = TripCardSlotsScope.maybeOf(context)?.session;
    // The same widgets locked and unlocked, so what is built here keeps its
    // state, its scroll position among it, when the lock changes.
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (session != null && !session.isNew) ...[
          session,
          tripCoursesList(ref.read).changes(session),
          tripItineraryDays(
            ref.read(itineraryDayRepositoryProvider),
          ).changes(session),
        ],
      ]),
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          if (session == null) {
            return builder(
              context,
              ref.watch(tripCoursesProvider(tripId)).value ?? const [],
              ref.watch(tripDaySpanProvider(tripId)).value,
            );
          }
          // A new trip has no courses until it exists.
          if (session.isNew) return builder(context, const [], null);
          return builder(
            context,
            tripCoursesInSitting(ref.watch, session) ?? const [],
            tripStoryDaySpan(
              trip: session.working,
              dives: ref.watch(divesForTripProvider(tripId)).value ?? const [],
              itineraryDays:
                  tripItineraryDays(
                    ref.read(itineraryDayRepositoryProvider),
                  ).current(session) ??
                  ref.watch(itineraryDaysProvider(tripId)).value ??
                  const [],
            ),
          );
        },
      ),
    );
  }
}
