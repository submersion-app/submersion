import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What a finished import of photos says: how many were imported, skipped
/// or failed, then on a line of its own how many the diver already had and
/// are now linked here instead of copied (issue #5272).
String importResultMessage(AppLocalizations l, ImportResult result) {
  final imported = result.imported.length;
  final failed = result.failures.length;
  final skipped = result.skippedDuplicates;
  final linked = result.linkedExisting;
  final String? counts;
  if (imported == 0 && failed == 0 && skipped == 0) {
    counts = linked > 0 ? null : l.media_import_importedPhotos(0);
  } else if (failed == 0 && skipped == 0) {
    counts = l.media_import_importedPhotos(imported);
  } else if (imported == 0 && skipped > 0 && failed == 0) {
    counts = l.media_import_allAlreadyLinked(skipped);
  } else if (imported > 0 && skipped > 0 && failed == 0) {
    counts = l.media_import_importedAndSkipped(imported, skipped);
  } else if (imported == 0 && failed > 0) {
    counts = l.media_import_failedToImport(failed);
  } else {
    counts = l.media_import_importedAndFailed(imported, failed);
  }
  return [
    ?counts,
    if (linked > 0) l.media_import_linkedExisting(linked),
  ].join('\n');
}
