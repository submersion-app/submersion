import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/providers/card_photo_providers.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_launcher.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_chooser_sheet.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// The cover a header holds (issue #2023): the one in the page's sitting
/// while the record is unlocked, else [storedId], resolved under the rule.
/// Data null for none.
AsyncValue<MediaItem?> watchHeldCover<T>(
  WidgetRef ref,
  BuildContext context, {
  required CoverOwner owner,
  required String ownerId,
  required String? storedId,
  required EditField<T, String?> field,
}) {
  final session = RecordEditScope.maybeOf<T>(context)?.session;
  final id = session == null ? storedId : session.valueOf(field);
  if (id == null) return const AsyncData(null);
  return ref.watch(
    coverMediaProvider((owner: owner, ownerId: ownerId, mediaId: id)),
  );
}

/// Whether [cover] is on its first read: it may yet turn out to qualify.
bool isReadingCover(AsyncValue<MediaItem?> cover) =>
    cover.isLoading && !cover.hasValue;

/// [watchHeldCover]'s photo. Null for none, or while the photo loads, so a
/// page with no cover never draws a band.
MediaItem? watchShownCover<T>(
  WidgetRef ref,
  BuildContext context, {
  required CoverOwner owner,
  required String ownerId,
  required String? storedId,
  required EditField<T, String?> field,
}) => watchHeldCover<T>(
  ref,
  context,
  owner: owner,
  ownerId: ownerId,
  storedId: storedId,
  field: field,
).value;

/// Passes over [item] for the rest of the session, so the next automatic
/// photo is tried (issue #6062). For a cover nobody chose: a chosen one
/// keeps its place and its placeholder.
void markCoverFailed(WidgetRef ref, MediaItem item) =>
    ref.read(failedCardPhotosProvider.notifier).markFailed(item.id);

/// Opens the cover photo in the viewer.
void openCoverPhoto(BuildContext context, MediaItem item) =>
    openMediaViewer(context, [item], item.id);

/// A [CoverBand] with the header card's rounded corners.
class HeaderCoverBand extends StatelessWidget {
  const HeaderCoverBand({
    super.key,
    required this.item,
    this.title,
    this.onImageFailed,
  });

  final MediaItem item;
  final String? title;

  /// As [CoverBand.onImageFailed].
  final VoidCallback? onImageFailed;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Radii.r12),
    child: CoverBand(
      item: item,
      title: title,
      onTap: () => openCoverPhoto(context, item),
      onImageFailed: onImageFailed,
    ),
  );
}

/// The cover controls of an unlocked header card (issue #2023): the held
/// cover's band, Choose and Remove. Holds the choice in [session] until
/// Save. Nothing for a record not saved yet, or one with no photo to
/// choose and no cover held.
class CoverEditor<T> extends ConsumerWidget {
  const CoverEditor({
    super.key,
    required this.session,
    required this.field,
    required this.owner,
    required this.ownerId,
    this.automaticBand,
  });

  final EditSession<T> session;
  final EditField<T, String?> field;
  final CoverOwner owner;
  final String ownerId;

  /// What stands in while no held cover is shown, with its own spacing
  /// below: a trip's automatic photo (issue #6062). Null for a record that
  /// picks none.
  final Widget? automaticBand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (session.isNew) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final id = session.valueOf(field);
        // A record with no photo to choose offers nothing, unless it holds
        // a cover to remove; nothing either while the photos are read.
        final candidates = ref
            .watch(coverCandidatesProvider((owner: owner, ownerId: ownerId)))
            .value;
        if (id == null && (candidates == null || candidates.isEmpty)) {
          return const SizedBox.shrink();
        }
        final held = id == null
            ? const AsyncData<MediaItem?>(null)
            : ref.watch(
                coverMediaProvider((
                  owner: owner,
                  ownerId: ownerId,
                  mediaId: id,
                )),
              );
        final item = held.value;
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s12,
            vertical: Spacing.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item != null) ...[
                HeaderCoverBand(item: item),
                const SizedBox(height: Spacing.s8),
              ] else if (!isReadingCover(held))
                ?automaticBand,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: CoverEditActions(
                  hasCover: id != null,
                  onChoose: () async {
                    final picked = await showCoverChooserSheet(
                      context,
                      owner: owner,
                      ownerId: ownerId,
                      currentId: id,
                    );
                    if (picked != null && !session.isDisposed) {
                      session.set(field, picked);
                    }
                  },
                  onRemove: () => session.set(field, null),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
