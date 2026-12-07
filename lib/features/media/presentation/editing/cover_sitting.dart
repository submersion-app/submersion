import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// [unlinkMediaInSitting], clearing the held cover ([coverField]) when its
/// photo is among [ids] (issue #2023): the band then stops showing a photo
/// on its way out, and Save writes no cover, as the gear photos card does.
void unlinkMediaClearingCover<T>(
  EditSession<T> session,
  Set<String> ids,
  EditField<T, String?> coverField,
) {
  unlinkMediaInSitting(session, ids);
  if (ids.contains(session.valueOf(coverField))) {
    session.set(coverField, null);
  }
}
