import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Lets [session], a trip's, hold photos its scans find (issue #4527, phase
/// 3, plan 10): written at its Save, each to its own dive, as the Photos
/// card's change. [read] must outlive the page (the provider container's).
void holdTripPhotos(EditSession<Trip> session, ProviderRead read) =>
    holdSittingMedia(
      session,
      SittingMediaWriters.forTrip(read, tripId: session.stored.id),
      cardId: TripCardId.photos.name,
    );

/// The photos [session]'s scans hold, as the grid shows them: those added,
/// and stored trip photos moved to a dive (issue #1746), on that dive.
List<MediaItem> heldTripPhotos(EditSession<Trip> session) {
  final held = sittingMedia(session);
  return [for (final a in held.added) a.preview, ...held.moved.values];
}

/// Takes held photo [id] back off.
void takeOutHeldPhoto(EditSession<Trip> session, String id) =>
    unlinkMediaInSitting(session, {id});

/// Takes back off every photo held for dive [diveId]: a dive the scan added
/// and the diver took out again takes its photos with it.
void takeOutHeldPhotosOfDive(EditSession<Trip> session, String diveId) {
  final ids = {
    for (final p in heldTripPhotos(session))
      if (p.diveId == diveId) p.id,
  };
  if (ids.isNotEmpty) unlinkMediaInSitting(session, ids);
}
