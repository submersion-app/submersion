import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// A trip's site wish list, held in its sitting: added, ticked off and
/// removed on the Dives tab while the page is unlocked, and written at Save
/// through [repository] (the app's provider where there is one, so a test
/// can stand in for it).
///
/// What the list holds lives in the sitting under its key, so every list
/// made by this function is the same list.
SittingList<Trip, TripSiteWish> tripSiteWishes(
  TripSiteWishRepository repository,
) => SittingList<Trip, TripSiteWish>(
  key: 'trip.siteWishes',
  cardId: TripCardId.siteWishes.name,
  read: (trip) => repository.getByTripId(trip.id),
  write: (trip, loaded, current) =>
      repository.applyChanges(trip.id, loaded, current),
);

/// [wishes] with a wish for [siteId] added, made at [now]; the same list when
/// the trip already wishes for that site.
List<TripSiteWish> withSiteWished(
  List<TripSiteWish> wishes, {
  required String tripId,
  required String siteId,
  required DateTime now,
}) {
  if (wishes.any((w) => w.siteId == siteId)) return wishes;
  return [
    ...wishes,
    TripSiteWish(
      id: tripSiteWishId(tripId, siteId),
      tripId: tripId,
      siteId: siteId,
      createdAt: now,
      updatedAt: now,
    ),
  ];
}

/// [wishes] with wish [id] ticked off at [now], or the tick taken back
/// when [checked] is false.
List<TripSiteWish> withWishCheckedOff(
  List<TripSiteWish> wishes,
  String id, {
  required bool checked,
  required DateTime now,
}) => [
  for (final w in wishes)
    if (w.id == id)
      w.copyWith(checkedOffAt: () => checked ? (w.checkedOffAt ?? now) : null)
    else
      w,
];

/// [wishes] without wish [id].
List<TripSiteWish> withoutWish(List<TripSiteWish> wishes, String id) => [
  for (final w in wishes)
    if (w.id != id) w,
];
