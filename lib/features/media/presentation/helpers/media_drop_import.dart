import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/open_dive_sitting_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_editing_page_provider.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_photo_import_helper.dart';
import 'package:submersion/features/equipment/presentation/providers/open_gear_sitting_provider.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/helpers/media_drop_destination.dart';
import 'package:submersion/features/media/presentation/helpers/photo_import_helper.dart';
import 'package:submersion/features/media/presentation/helpers/site_media_import_helper.dart';
import 'package:submersion/features/media/presentation/pages/media_import_view.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_media_import_helper.dart';
import 'package:submersion/features/trips/presentation/providers/open_trip_sitting_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Imports photos and videos dropped onto the app window. [folderPaths] names
/// the paths found in dropped folders, whose files a dive takes only once they
/// are placed (see `FilesTabState.folderPaths`).
typedef MediaDropHandler =
    Future<void> Function(
      BuildContext context,
      WidgetRef ref,
      MediaDropDestination destination,
      List<String> paths, {
      Set<String> folderPaths,
    });

/// Opens the importer [destination] names, with the dropped [paths] staged
/// in the picker's Files tab for review: the same importer the dive, site or
/// Media section's own "add" action opens, so a drop links files exactly the
/// way picking them does (issue #2488).
///
/// A dive deleted between the drop and this lookup falls back to the Media
/// section's importer, which matches the files to dives by capture time.
///
/// A dive takes files only in its open sitting, held there until Save,
/// whether its own page or the list pane shows it; a drop on a locked dive
/// or one being saved is refused with a hint (issue #4527). So does a site
/// whose page edits in place; on any other site's page the files are
/// imported at once. A gear item takes photos as a dive does: held in its
/// open sitting, refused with a hint while it is locked (issue #5374).
Future<void> importDroppedMedia(
  BuildContext context,
  WidgetRef ref,
  MediaDropDestination destination,
  List<String> paths, {
  Set<String> folderPaths = const {},
}) async {
  final target = destination.target;
  if (target is SiteAttachTarget) {
    final page = ref.read(siteEditingPageProvider);
    switch (siteDropAnswer(page: page, siteId: target.siteId)) {
      case SiteDropAnswer.importNow:
        return _importDropped(context, ref, destination, paths);
      case SiteDropAnswer.refuse:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.diveSites_media_dropUnlockHint)),
        );
      case SiteDropAnswer.hold:
        final session = page!.session!;
        page.showMediaCard();
        await _holdSiteDropped(context, ref, session, paths);
    }
    return;
  }
  if (target is EquipmentAttachTarget) {
    final open = openGearSittingFor(
      ref.read(openGearSittingsProvider),
      target.equipmentId,
    );
    switch (gearDropAnswer(open: open, equipmentId: target.equipmentId)) {
      case GearDropAnswer.refuse:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.equipment_photos_dropUnlockHint)),
        );
      case GearDropAnswer.hold:
        open!.showPhotosCard();
        // coverage:ignore-start
        // Ends in showPhotoPicker, like _holdDropped below.
        await GearPhotoImportHelper.holdPhotosInSitting(
          context: context,
          ref: ref,
          session: open.session!,
          initialFilePaths: paths,
        );
      // coverage:ignore-end
    }
    return;
  }
  if (target is TripAttachTarget) {
    final open = openTripSittingFor(
      ref.read(openTripSittingsProvider),
      target.tripId,
    );
    final session = tripDropSitting(open: open, tripId: target.tripId);
    if (session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.trips_photos_dropUnlockHint)),
      );
      return;
    }
    open!.showPhotos();
    // coverage:ignore-start
    // Ends in showPhotoPicker, like _holdDropped below.
    await TripMediaImportHelper.addPhotosInSitting(
      context,
      ref,
      session,
      initialFilePaths: paths,
    );
    // coverage:ignore-end
    return;
  }
  if (target is! DiveAttachTarget) {
    return _importDropped(context, ref, destination, paths);
  }
  final open = ref.read(openDiveSittingProvider);
  switch (diveDropAnswer(open: open, diveId: target.diveId)) {
    case DiveDropAnswer.refuse:
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.diveLog_media_dropUnlockHint)),
      );
    case DiveDropAnswer.hold:
      final session = open!.session;
      open.showMediaCard();
      // coverage:ignore-start
      // Ends in showPhotoPicker, like _holdDropped below; see the note there.
      await _holdDropped(
        context,
        ref,
        session,
        paths,
        folderPaths: folderPaths,
      );
    // coverage:ignore-end
  }
}

// coverage:ignore-start
// Every branch ends in showPhotoPicker, a full-screen page tied to
// photo_manager and the platform photo library, which flutter_test cannot
// drive. Choosing the destination is mediaDropDestinationFor's job, covered
// by media_drop_destination_test; handing it here is covered by
// global_drop_target_test, and the answer for a dive by
// open_dive_sitting_provider_test and media_drop_import_test.
Future<void> _holdDropped(
  BuildContext context,
  WidgetRef ref,
  EditSession<Dive> session,
  List<String> paths, {
  required Set<String> folderPaths,
}) async {
  await PhotoImportHelper.importPhotosForDive(
    context: context,
    ref: ref,
    dive: session.working,
    initialFilePaths: paths,
    initialFolderPaths: folderPaths,
    onHold: (adds) => addMediaToSitting(session, adds),
  );
}

Future<void> _holdSiteDropped(
  BuildContext context,
  WidgetRef ref,
  EditSession<DiveSite> session,
  List<String> paths,
) async {
  await SiteMediaImportHelper.importPhotosForSite(
    context: context,
    ref: ref,
    siteId: session.stored.id,
    initialFilePaths: paths,
    onHold: (adds) => addMediaToSitting(session, adds),
    unlinkedInSitting: sittingMedia(session).unlinked,
  );
}

Future<void> _importDropped(
  BuildContext context,
  WidgetRef ref,
  MediaDropDestination destination,
  List<String> paths,
) async {
  final target = destination.target;
  if (target is SiteAttachTarget) {
    await SiteMediaImportHelper.importPhotosForSite(
      context: context,
      ref: ref,
      siteId: target.siteId,
      initialFilePaths: paths,
    );
    return;
  }
  if (target is DiveAttachTarget) {
    final dive = await ref
        .read(diveRepositoryProvider)
        .getDiveById(target.diveId);
    if (!context.mounted) return;
    if (dive != null) {
      await PhotoImportHelper.importPhotosForDive(
        context: context,
        ref: ref,
        dive: dive,
        initialFilePaths: paths,
      );
      return;
    }
  }
  await MediaImportView.launchImport(context, ref, initialFilePaths: paths);
}

// coverage:ignore-end
