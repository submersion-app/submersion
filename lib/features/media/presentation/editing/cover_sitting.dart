import 'package:flutter/material.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// [unlinkMediaInSitting], clearing the held cover ([coverField]) when its
/// photo is among [ids] (issue #2023): the band then stops showing a photo
/// on its way out, and Save writes no cover, as the gear photos card does.
///
/// A photo in [stillQualifies] keeps the held cover: it still stands for
/// the record once unlinked (a site attachment that is also a photo of a
/// dive there). Save checks the cover again, so a guess here costs nothing.
void unlinkMediaClearingCover<T>(
  EditSession<T> session,
  Set<String> ids,
  EditField<T, String?> coverField, {
  Set<String> stillQualifies = const {},
}) {
  unlinkMediaInSitting(session, ids);
  final held = session.valueOf(coverField);
  if (ids.contains(held) && !stillQualifies.contains(held)) {
    session.set(coverField, null);
  }
}

/// In an open media card, the one checked photo or video becomes the
/// record's held cover ([field]), or stops being it (issue #2023); held
/// until Save. Null outside a sitting ([editing] null) or for anything but
/// one photo or video checked, the items CoverPhotoRepository lets stand for
/// a record (a video through its poster frame, issue #5767). Never a
/// signature: a buddy signature parses as a photo and only
/// [MediaItem.isSignature] tells it apart.
BulkAction? coverSelectionAction<T>(
  BuildContext context, {
  required EditSession<T>? editing,
  required EditField<T, String?> field,
  required Set<String> checkedIds,
  required List<MediaItem> media,
}) {
  if (editing == null || checkedIds.length != 1) return null;
  final id = checkedIds.single;
  final qualifies = media.any(
    (m) =>
        m.id == id &&
        !m.isSignature &&
        (m.mediaType == MediaType.photo || m.isVideo),
  );
  if (!qualifies) return null;
  final isCover = editing.valueOf(field) == id;
  return BulkAction(
    id: 'setCover',
    icon: isCover ? Icons.star : Icons.star_outline,
    label: isCover
        ? context.l10n.media_cover_remove
        : context.l10n.media_cover_useAsCover,
    maxCount: 1,
    onInvoke: () async {
      editing.set(field, isCover ? null : id);
      return BulkActionOutcome.completed;
    },
  );
}
