import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/pages/photo_picker_page.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_photos_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Adds photos to a trip itself (issue #1746): the picker opens over all
/// time (a trip's photos may be from the day before it), and what is picked
/// is held in the trip's sitting until Save, as the Scan's photos are. The
/// trip page always edits in a sitting, so nothing is written here.
class TripMediaImportHelper {
  /// Opens the picker for the trip [session] edits and holds the picks.
  /// [initialFilePaths] are files already in hand (a desktop drop), opened
  /// in the picker's Files tab for review.
  static Future<void> addPhotosInSitting(
    BuildContext context,
    WidgetRef ref,
    EditSession<Trip> session, {
    List<String>? initialFilePaths,
  }) async {
    if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) return;
    final tripId = session.stored.id;
    final linked = await tripMediaAndHeld(ref, session);
    final alreadyLinkedIds = await ref
        .read(linkedGalleryAssetsProvider)
        .idsOnThisDevice(linked);
    if (!context.mounted) return;
    void onHold(List<HeldMediaAdd> adds) {
      if (session.isDisposed || session.isFrozen) return;
      addMediaToSitting(session, adds);
    }

    // coverage:ignore-start
    // showPhotoPicker drives a full-screen page tied to photo_manager and the
    // platform photo library; not unit-testable from flutter_test.
    final selected = await showPhotoPicker(
      context: context,
      diveStartTime: DateTime.fromMillisecondsSinceEpoch(0),
      diveEndTime: DateTime.now().add(const Duration(days: 1)),
      buffer: Duration.zero,
      alreadyLinkedIds: alreadyLinkedIds,
      target: TripAttachTarget(tripId),
      initialFilePaths: initialFilePaths,
      onHold: onHold,
    );
    // coverage:ignore-end
    await holdSelectedAssets(
      ref: ref,
      tripId: tripId,
      selectedAssets: selected,
      linked: linked,
      onHold: onHold,
    );
  }

  /// Hands [selectedAssets] to [onHold] as the rows on trip [tripId] the
  /// import would write, less those [linked] (the trip's media and what the
  /// sitting holds) already stands for. Writes none. Returns whether there
  /// were any.
  static Future<bool> holdSelectedAssets({
    required WidgetRef ref,
    required String tripId,
    required List<AssetInfo>? selectedAssets,
    required List<MediaItem> linked,
    required MediaHoldSink onHold,
  }) async {
    if (selectedAssets == null || selectedAssets.isEmpty) return false;
    final prepared = await ref
        .read(mediaImportServiceProvider)
        .prepareForTrip(
          selectedAssets: selectedAssets,
          tripId: tripId,
          linked: linked,
        );
    if (prepared.isEmpty) return false;
    onHold([for (final p in prepared) HeldMediaRow(p)]);
    return true;
  }

  /// The trip's media as the active profile's gallery shows it, its dives'
  /// and its own, and what [session] holds. Scoped as Scan's read is, so a
  /// photo only another profile's dive holds is not taken as already on the
  /// trip.
  static Future<List<MediaItem>> tripMediaAndHeld(
    WidgetRef ref,
    EditSession<Trip> session,
  ) async {
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    return [
      ...await ref
          .read(tripMediaRepositoryProvider)
          .getMediaForTrip(session.stored.id, diverId: diverId),
      ...heldTripPhotos(session),
    ];
  }
}
