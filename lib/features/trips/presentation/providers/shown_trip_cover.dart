import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_editor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';

/// The photo at the top of a trip's page, and whether the app picked it
/// ([automaticTripCoverProvider]) rather than the diver.
typedef ShownTripCover = ({MediaItem item, bool isAutomatic});

/// What the header of [trip] shows (issues #2023 and #6062): the cover its
/// diver chose, else one of the trip's own photos while the Automatic trip
/// photo setting is on. Null for none, and while the chosen cover is still
/// read, so an automatic photo never flashes ahead of it.
ShownTripCover? watchShownTripCover(
  WidgetRef ref,
  BuildContext context,
  Trip trip,
) {
  final chosen = watchHeldCover<Trip>(
    ref,
    context,
    owner: CoverOwner.trip,
    ownerId: trip.id,
    storedId: trip.coverMediaId,
    field: tripCoverField,
  );
  if (isReadingCover(chosen)) return null;
  if (chosen.value case final item?) return (item: item, isAutomatic: false);
  final picked = watchAutomaticTripCover(ref, trip.id);
  return picked == null ? null : (item: picked, isAutomatic: true);
}

/// Passes over [item], an automatic photo of [tripId], for the current
/// profile and the rest of the session, so the next one is tried. A chosen
/// cover is never passed over: it keeps its place and its placeholder.
void markTripCoverFailed(WidgetRef ref, String tripId, MediaItem item) {
  final viewerId = ref.read(validatedCurrentDiverIdProvider).value;
  final key = (tripId: tripId, viewerId: viewerId);
  ref.read(failedAutomaticCoversProvider(key).notifier).markFailed(item.id);
}

/// The photo [tripId] shows when it has no chosen cover, or null with the
/// setting off or nothing to show.
MediaItem? watchAutomaticTripCover(WidgetRef ref, String tripId) =>
    ref.watch(autoTripCoverProvider)
    ? ref.watch(automaticTripCoverProvider(tripId))
    : null;
