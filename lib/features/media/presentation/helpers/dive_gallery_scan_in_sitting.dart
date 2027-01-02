import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// How far either side of a dive to look for the dives it could share
/// photos with. Two days, as `DiveLinkMatcher.window` uses, covers a long
/// dive and a camera clock a day out.
const Duration _neighbourReach = Duration(days: 2);

/// The dive page's gallery scan, for the open Media card (issue #4527): the
/// photos the gallery holds for the dive's time are found and confirmed as
/// today, then held in [session] until Save instead of linked at once.
///
/// The dives either side whose match windows overlap this one's take part in
/// the match, so a photo taken during the next dive is not offered here just
/// because this dive's post-buffer reaches it (issue #5355), and a photo
/// already on one of them is not linked a second time.
Future<void> scanGalleryInSitting(
  BuildContext context,
  WidgetRef ref,
  EditSession<Dive> session,
) async {
  if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final dive = session.working;
  final mediaRepo = ref.read(mediaRepositoryProvider);
  final importService = ref.read(mediaImportServiceProvider);
  final linkedGalleryAssets = ref.read(linkedGalleryAssetsProvider);
  final photoPickerService = ref.read(photoPickerServiceProvider);
  final neighbours = TripMediaScanner.neighboursOf(
    dive,
    await ref
        .read(diveRepositoryProvider)
        .getDivesInRange(
          dive.dateTime.subtract(_neighbourReach),
          dive.dateTime.add(_neighbourReach),
          diverId: dive.diverId,
        ),
  );
  final held = sittingMedia(session);
  final assets = await TripMediaScanner.scanGalleryForDive(
    dive: dive,
    neighbours: neighbours,
    linked: [
      for (final id in [dive.id, for (final n in neighbours) n.id])
        for (final row in await mediaRepo.getGalleryLinksForDive(id))
          // A connector's photo this edit removes may be replaced by the
          // gallery's (issue #6293).
          if (row.sourceType != MediaSourceType.serviceConnector ||
              !held.unlinked.contains(row.id))
            row,
      // One this edit adds, or moves here from the trip, is not on the dive
      // in the database until Save.
      for (final row in [
        for (final add in held.added) add.preview,
        ...held.moved.values,
      ])
        if (row.sourceType == MediaSourceType.serviceConnector) row,
    ],
    linkedGalleryAssets: linkedGalleryAssets,
    photoPickerService: photoPickerService,
  );
  if (!context.mounted) return;
  if (assets == null || assets.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          assets == null
              ? l10n.media_diveScan_accessDenied
              : l10n.media_diveScan_noPhotosFound,
        ),
      ),
    );
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.media_diveScan_foundTitle),
      content: Text(l10n.media_diveScan_foundPhotos(assets.length)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.media_diveScan_cancelButton),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.media_diveScan_linkButton(assets.length)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final prepared = await importService.prepareForDive(
    selectedAssets: assets,
    dive: dive,
  );
  if (session.isDisposed || session.isFrozen) return;
  addMediaToSitting(session, [for (final p in prepared) HeldMediaRow(p)]);
}
