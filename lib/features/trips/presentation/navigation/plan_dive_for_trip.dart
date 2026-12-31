import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/planned_dive_day.dart';

/// Opens a new planned dive already on [trip] (issue #5245), dated as
/// [plannedDiveDayForTrip] says. The dive is linked to the trip as it is
/// created, so it needs no "Find matching dives" afterwards.
Future<void> planDiveForTrip(BuildContext context, Trip trip) => context.push(
  Uri(path: '/dives/new', queryParameters: {'tripId': trip.id}).toString(),
  extra: DivePrefill(
    isPlanned: true,
    dateTime: plannedDiveDayForTrip(trip, clock.now()),
  ),
);
