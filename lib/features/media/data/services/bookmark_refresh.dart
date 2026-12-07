import 'dart:typed_data';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';

const _log = LoggerService('BookmarkRefresh', category: LogCategory.media);

/// Stores [refreshed] in place of the bookmark under [bookmarkRef]: the fresh
/// bookmark a resolve minted because the stored one was stale (the file
/// moved, or its folder or volume was renamed), as Apple advises, so a later
/// move cannot leave it unresolvable (issue #5502). The ref stays the same,
/// so no database row changes.
///
/// Best-effort: a failed write is logged and the read that found the stale
/// bookmark goes on, since the old bookmark still resolves for now. Nothing
/// to do when [refreshed] is null.
Future<void> storeRefreshedBookmark(
  LocalBookmarkStorage storage,
  String bookmarkRef,
  Uint8List? refreshed,
) async {
  if (refreshed == null) return;
  try {
    await storage.write(bookmarkRef, refreshed);
    _log.info('Refreshed a stale bookmark: $bookmarkRef');
  } on Object catch (e, stackTrace) {
    _log.warning(
      'A stale bookmark could not be refreshed: $bookmarkRef',
      error: e,
      stackTrace: stackTrace,
    );
  }
}
