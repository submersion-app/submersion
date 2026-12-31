import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_check_ins_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/pages/photo_picker_page.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Adds photos to a gear item (issue #3355), and to one of its check-ins
/// when [observationId] is given. Mirrors `SiteMediaImportHelper`: the
/// picker opens over all time (a gear item has no dive window), and the
/// Files and URL tabs write their own rows through the
/// [EquipmentAttachTarget].
class GearPhotoImportHelper {
  /// Opens the photo picker and links the selection. Returns true if
  /// anything was linked.
  static Future<bool> importPhotos({
    required BuildContext context,
    required WidgetRef ref,
    required String equipmentId,
    String? observationId,
  }) async {
    // As this device knows them: a row linked on another device carries that
    // device's asset id (#885).
    final alreadyLinkedIds = await ref
        .read(linkedGalleryAssetsProvider)
        .idsOnThisDevice(
          await ref
              .read(gearPhotoRepositoryProvider)
              .galleryLinksFor(equipmentId),
        );
    if (!context.mounted) return false;
    // coverage:ignore-start
    // showPhotoPicker drives a full-screen page tied to photo_manager and the
    // platform photo library; not unit-testable from flutter_test.
    final selectedAssets = await showPhotoPicker(
      context: context,
      diveStartTime: DateTime.fromMillisecondsSinceEpoch(0),
      diveEndTime: DateTime.now().add(const Duration(days: 1)),
      buffer: Duration.zero,
      alreadyLinkedIds: alreadyLinkedIds,
      target: EquipmentAttachTarget(equipmentId, observationId: observationId),
    );
    // coverage:ignore-end
    if (!context.mounted) return false;
    return linkSelectedAssets(
      context: context,
      ref: ref,
      equipmentId: equipmentId,
      observationId: observationId,
      selectedAssets: selectedAssets,
    );
  }

  /// Opens the photo picker for the item's own photos in [session], its
  /// sitting, and holds what is picked there until Save: the Photos card's
  /// Add and a photo dropped on the item (issue #5374) alike.
  /// [initialFilePaths] are files already in hand (a desktop drop), opened
  /// in the picker's Files tab for review.
  static Future<bool> holdPhotosInSitting({
    required BuildContext context,
    required WidgetRef ref,
    required EditSession<EquipmentItem> session,
    List<String>? initialFilePaths,
  }) => holdPhotos(
    context: context,
    ref: ref,
    equipmentId: session.stored.id,
    initialFilePaths: initialFilePaths,
    // What the sitting unlinks here or on a check-in is gone at Save.
    ignoringMediaIds: {
      ...sittingMedia(session).unlinked,
      ...checkInPhotoUnlinks(session),
    },
    // A photo a check-in in the sitting holds is on the item already.
    onHold: (adds) => addMediaToSitting(
      session,
      photosNotHeld(adds, checkInPhotoKeys(session)),
    ),
  );

  /// Opens the photo picker for a sitting on the item (issue #4527, phase 3,
  /// plan 6) and hands [onHold] what it would link, for a check-in
  /// [observationId] when given: the rows are built now and written at Save.
  /// [ignoringMediaIds] are photos the sitting has unlinked, which may be
  /// picked again; [initialFilePaths] are files already in hand. Returns
  /// true if anything was handed over.
  static Future<bool> holdPhotos({
    required BuildContext context,
    required WidgetRef ref,
    required String equipmentId,
    String? observationId,
    Set<String> ignoringMediaIds = const {},
    List<String>? initialFilePaths,
    required MediaHoldSink onHold,
  }) async {
    final importService = ref.read(mediaImportServiceProvider);
    final alreadyLinkedIds = await ref
        .read(linkedGalleryAssetsProvider)
        .idsOnThisDevice([
          for (final row
              in await ref
                  .read(gearPhotoRepositoryProvider)
                  .galleryLinksFor(equipmentId))
            if (!ignoringMediaIds.contains(row.id)) row,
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
      target: EquipmentAttachTarget(equipmentId, observationId: observationId),
      onHold: onHold,
      initialFilePaths: initialFilePaths,
    );
    // coverage:ignore-end
    if (selectedAssets == null || selectedAssets.isEmpty) return false;
    final prepared = await importService.prepareForEquipment(
      selectedAssets: selectedAssets,
      equipmentId: equipmentId,
      observationId: observationId,
      ignoringMediaIds: ignoringMediaIds,
    );
    if (prepared.isEmpty) return false;
    onHold([for (final p in prepared) HeldMediaRow(p)]);
    return true;
  }

  /// Links [selectedAssets] to the item, refreshes the gear photo providers
  /// and reports the outcome in a SnackBar. Split from [importPhotos]
  /// because the picker cannot run under flutter_test.
  static Future<bool> linkSelectedAssets({
    required BuildContext context,
    required WidgetRef ref,
    required String equipmentId,
    String? observationId,
    required List<AssetInfo>? selectedAssets,
  }) async {
    if (selectedAssets == null || selectedAssets.isEmpty) return false;
    try {
      final result = await ref
          .read(mediaImportServiceProvider)
          .importPhotosForEquipment(
            selectedAssets: selectedAssets,
            equipmentId: equipmentId,
            observationId: observationId,
          );
      ref.invalidate(identificationPhotosProvider(equipmentId));
      ref.invalidate(checkInPhotosProvider(equipmentId));
      if (observationId != null) {
        ref.invalidate(observationPhotosProvider(observationId));
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            // Re-picked photos already on the item are skipped, and ones
            // already in the library linked (#5272); say so rather than
            // reporting a bare "0 imported".
            content: Text(
              [
                // Every pick already in the library: only that is said.
                if (result.imported.isNotEmpty ||
                    result.skippedDuplicates > 0 ||
                    result.linkedExisting == 0)
                  result.skippedDuplicates > 0
                      ? context.l10n.media_import_importedAndSkipped(
                          result.imported.length,
                          result.skippedDuplicates,
                        )
                      : context.l10n.media_import_importedPhotos(
                          result.imported.length,
                        ),
                if (result.linkedExisting > 0)
                  context.l10n.media_import_linkedExisting(
                    result.linkedExisting,
                  ),
              ].join('\n'),
            ),
          ),
        );
      }
      return result.imported.isNotEmpty || result.linkedExisting > 0;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.media_import_failedToImportError(e.toString()),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return false;
    }
  }
}
