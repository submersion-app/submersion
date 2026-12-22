import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart'
    show ProviderRead;
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _log = LoggerService('DiveCenterPhotosSitting');

/// Holds the center's own photos in [session] (issue #1744): adds and
/// unlinks wait for Save, written with [read]'s writers, which must outlive
/// the page. A new center's sitting holds none: its Photos card appears
/// once the center is saved.
void holdDiveCenterPhotos(EditSession<DiveCenter> session, ProviderRead read) {
  if (session.isNew) return;
  holdSittingMedia(
    session,
    SittingMediaWriters.forDiveCenter(read, centerId: session.stored.id),
    cardId: DiveCenterCardId.photos.name,
  );
}

/// Uploads, and the remote deletes the unlinks held, once the sitting has
/// committed: each on its own, so one that fails never reads as a failed
/// save.
Future<void> diveCenterPhotosAfterCommit(
  EditSession<DiveCenter> session,
) async {
  for (final step in mediaAfterCommit(session)) {
    try {
      await step();
    } catch (error, stackTrace) {
      _log.error(
        'Media follow-up after saving dive center ${session.stored.id} failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
