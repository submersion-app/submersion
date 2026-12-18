import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:submersion/features/nav_track/data/services/nav_track_import_service.dart';
import 'package:submersion/features/nav_track/domain/dive_route_link_draft.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_import_review_page.dart';

// The ways into the route review page, apart from the page itself so that
// file stays within the size limit. The page file exports this one, so
// callers import the page alone.

/// Pushes the route review page for [bytes] freshly picked/dropped as
/// [fileName] and returns once the diver leaves it (whether or not they
/// saved). The entry points that recognise a Seacraft ENC file (the
/// universal import wizard's hand-off card, the GPS logger's "Import track"
/// and the routes area's own import button) call this, and the Dive Edit
/// page's route sheet calls [navigateToNavTrackReviewForResult]. None of
/// them builds the page itself, so a route path or a button label never
/// needs to be duplicated.
///
/// [preview] is passed by a caller that already parsed the file itself to
/// report a failed parse in place (the routes area and the Dive Edit route
/// sheet); see [NavTrackImportReviewPage.preview].
Future<void> navigateToNavTrackReview(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
  NavTrackImportPreview? preview,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        preview: preview,
      ),
    ),
  );
}

/// What the review page pops with in return mode: the route to link, and
/// for a stored route the diver chose to update from this file, the update
/// itself (issue #4231). That update is not written yet: the caller stages
/// it until its own Save, so a cancelled edit leaves the stored route as it
/// was. A new route comes back with no update, already stored unlinked.
typedef NavTrackImportResult = ({
  String routeId,
  StagedRouteFileUpdate? update,
});

/// Opens the review page in return mode, for a caller that links the route
/// itself later (the Dive Edit page's route sheet, which stages links until
/// the dive is saved). The page hides its dive picker, saves the route
/// unlinked, and pops with the result instead of opening the route. Null
/// when the diver leaves without saving.
Future<NavTrackImportResult?> navigateToNavTrackReviewForResult(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
  NavTrackImportPreview? preview,
}) {
  return Navigator.of(context).push<NavTrackImportResult>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        preview: preview,
        returnResult: true,
      ),
    ),
  );
}

/// Opens the review page for a route the Seacraft ENC download page fetched
/// (design spec 2026-12-09-seacraft-enc-ble-import-design.md, D10): the page
/// works as usual but closes itself after saving, back to the download page,
/// which keeps downloading underneath. True when the route was saved (new or
/// as an update), false or null when the diver left without saving.
Future<bool?> navigateToNavTrackReviewAndClose(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        closeOnSave: true,
      ),
    ),
  );
}
