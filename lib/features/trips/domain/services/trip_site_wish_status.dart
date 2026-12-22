import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

/// Where a wish stands, in the order a diver works through it.
enum TripSiteWishState {
  /// Wanted, with no dive at the site on the trip yet.
  wished,

  /// A dive at the site is planned on the trip and nobody has dived it.
  planned,

  /// Ticked off by hand, with no dive at the site logged on the trip.
  checkedOff,

  /// A dive at the site is logged on the trip.
  dived;

  /// Whether the wish is met: dived, or ticked off.
  bool get isDone => this == dived || this == checkedOff;
}

/// A wish's state, with the dives on the trip that put it there.
class TripSiteWishStatus {
  const TripSiteWishStatus({
    required this.state,
    this.plannedDives = const [],
    this.loggedDives = const [],
  });

  final TripSiteWishState state;

  /// The trip's undived plans at the site, in entry-time order.
  final List<Dive> plannedDives;

  /// The trip's logged dives at the site, in entry-time order.
  final List<Dive> loggedDives;
}

/// Where [wish] stands among [dives], the trip's dives (its side trips'
/// included), of which [undivedPlanIds] name the plans nobody has dived.
///
/// A logged dive at the site meets the wish whether or not it was ticked off;
/// a tick meets it without one; an undived plan at the site plans it.
TripSiteWishStatus tripSiteWishStatus(
  TripSiteWish wish,
  List<Dive> dives,
  Set<String> undivedPlanIds,
) {
  final atSite = [
    for (final d in dives)
      if (d.site?.id == wish.siteId) d,
  ]..sort((a, b) => a.effectiveEntryTime.compareTo(b.effectiveEntryTime));
  final planned = [
    for (final d in atSite)
      if (undivedPlanIds.contains(d.id)) d,
  ];
  final logged = [
    for (final d in atSite)
      if (!undivedPlanIds.contains(d.id)) d,
  ];
  final state = logged.isNotEmpty
      ? TripSiteWishState.dived
      : wish.isCheckedOff
      ? TripSiteWishState.checkedOff
      : planned.isNotEmpty
      ? TripSiteWishState.planned
      : TripSiteWishState.wished;
  return TripSiteWishStatus(
    state: state,
    plannedDives: planned,
    loggedDives: logged,
  );
}

/// [wishes] in the order the list shows them: those still to do first, then
/// those done, each group in the order they were added.
List<TripSiteWish> orderTripSiteWishes(
  List<TripSiteWish> wishes,
  TripSiteWishState Function(TripSiteWish wish) stateOf,
) {
  int byAdded(TripSiteWish a, TripSiteWish b) {
    final c = a.createdAt.compareTo(b.createdAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  final open = [
    for (final w in wishes)
      if (!stateOf(w).isDone) w,
  ]..sort(byAdded);
  final done = [
    for (final w in wishes)
      if (stateOf(w).isDone) w,
  ]..sort(byAdded);
  return [...open, ...done];
}

/// The day a dive planned from a wish on [trip] starts on: today while the
/// trip is under way, else the trip's first day.
DateTime wishPlanDate(
  ({DateTime startDate, DateTime endDate}) trip,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final start = DateTime(
    trip.startDate.year,
    trip.startDate.month,
    trip.startDate.day,
  );
  final end = DateTime(trip.endDate.year, trip.endDate.month, trip.endDate.day);
  if (!today.isBefore(start) && !today.isAfter(end)) return today;
  return start;
}
