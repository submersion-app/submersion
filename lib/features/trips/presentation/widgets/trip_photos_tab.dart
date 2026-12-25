import 'package:flutter/material.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_media_import_helper.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_in_sitting.dart';
import 'package:submersion/features/trips/presentation/pages/trip_gallery_page.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_held_photos.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_photo_section.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_satellite.dart';

/// The Photos tab: the trip's photo section on its own scroll.
///
/// On a trip page that edits in place (issue #4527) it is the Photos card:
/// Scan photos, Add photos (and Lightroom, while it is offered) unlock a
/// locked page first, and the photos found wait for Save, shown apart until
/// then.
class TripPhotosTab extends ConsumerWidget {
  final String tripId;

  const TripPhotosTab({super.key, required this.tripId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = TripCardSlotsScope.maybeOf(context);
    if (slots == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: TripPhotoSection(tripId: tripId),
      );
    }
    void run(
      Future<void> Function(BuildContext, WidgetRef, EditSession<Trip>) scan,
    ) {
      final session = slots.session ?? slots.unlockAt(TripCardId.photos);
      if (session != null) scan(context, ref, session);
    }

    final session = slots.session;
    // Scans find photos by the trip's dates: none for a trip not dated yet
    // (issue #5287). Adding photos by hand still works.
    final dated = slots.shown.hasDates && offersLogbookChanges;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TripPhotoSection(
            tripId: tripId,
            onScanPressed: dated ? () => run(scanTripPhotosInSitting) : null,
            // Photos on the trip itself (issue #1746): like Scan, a tap on
            // a locked trip unlocks it first. A browser links none.
            onAddPressed: ref.watch(deviceCapabilitiesProvider).mediaAttach
                ? () => run(TripMediaImportHelper.addPhotosInSitting)
                : null,
            onLightroomScanPressed: dated
                ? () => run(scanLightroomForTripInSitting)
                : null,
            // None where media is read-only (a browser), as on the dive card,
            // or for a trip not dated yet.
            onImmichScanPressed:
                dated && ref.watch(deviceCapabilitiesProvider).mediaAttach
                ? () => run(scanImmichForTripInSitting)
                : null,
            // The gallery follows the trip's lock: handed the sitting while
            // the page is unlocked, it scans into it; locked, it scans not.
            onOpenGallery: (context) => pushRecordSatellite<Trip, void>(
              context,
              builder: (sitting) =>
                  TripGalleryPage(tripId: tripId, sitting: sitting),
            ),
          ),
          if (session != null) TripHeldPhotos(session: session),
        ],
      ),
    );
  }
}
