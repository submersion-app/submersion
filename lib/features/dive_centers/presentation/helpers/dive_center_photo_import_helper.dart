import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/pages/photo_picker_page.dart';
import 'package:submersion/features/media/presentation/providers/dive_center_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Adds photos to a dive center (issue #1744), held in its sitting until
/// Save. Mirrors `GearPhotoImportHelper`: the picker opens over all time
/// (a center has no dive window), and the Files and URL tabs hand their own
/// rows to the sitting through the [DiveCenterAttachTarget]. Every pick is
/// a link to the original; nothing is copied into the app's storage.
class DiveCenterPhotoImportHelper {
  /// Opens the photo picker for the center in [session] and holds what is
  /// picked until Save. Photos the sitting has unlinked may be picked
  /// again. Returns true if anything was handed over.
  static Future<bool> holdPhotosInSitting({
    required BuildContext context,
    required WidgetRef ref,
    required EditSession<DiveCenter> session,
  }) async {
    final centerId = session.stored.id;
    // Read before the picker: the card can be rebuilt while it is open.
    final importService = ref.read(mediaImportServiceProvider);
    final ignoring = sittingMedia(session).unlinked;
    void onHold(List<HeldMediaAdd> adds) => addMediaToSitting(session, adds);
    final alreadyLinkedIds = await ref
        .read(linkedGalleryAssetsProvider)
        .idsOnThisDevice([
          for (final row
              in await ref
                  .read(diveCenterMediaRepositoryProvider)
                  .getGalleryLinksForDiveCenter(centerId))
            if (!ignoring.contains(row.id)) row,
        ]);
    if (!context.mounted) return false;
    // coverage:ignore-start
    // showPhotoPicker drives a full-screen page tied to photo_manager and the
    // platform photo library; not unit-testable from flutter_test. Its Files
    // and URL tabs hand their own rows to [onHold].
    final selectedAssets = await showPhotoPicker(
      context: context,
      diveStartTime: DateTime.fromMillisecondsSinceEpoch(0),
      diveEndTime: DateTime.now().add(const Duration(days: 1)),
      buffer: Duration.zero,
      alreadyLinkedIds: alreadyLinkedIds,
      target: DiveCenterAttachTarget(centerId),
      onHold: onHold,
    );
    // coverage:ignore-end
    if (selectedAssets == null || selectedAssets.isEmpty) return false;
    final prepared = await importService.prepareForDiveCenter(
      selectedAssets: selectedAssets,
      diveCenterId: centerId,
      ignoringMediaIds: ignoring,
    );
    if (prepared.isEmpty) return false;
    onHold([for (final p in prepared) HeldMediaRow(p)]);
    return true;
  }
}
