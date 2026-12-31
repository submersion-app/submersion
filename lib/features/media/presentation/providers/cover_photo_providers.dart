import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo_tuning.dart';
import 'package:submersion/features/dive_log/presentation/providers/card_photo_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

final _log = LoggerService.forClass(CoverPhotoRepository);

/// Cover photos for sites, dives and trips (issue #2023).
final coverPhotoRepositoryProvider = Provider<CoverPhotoRepository>(
  (ref) => CoverPhotoRepository(),
);

/// A record and the cover id the caller holds: the stored one on a locked
/// page, the sitting's on an unlocked one.
typedef CoverRef = ({CoverOwner owner, String ownerId, String? mediaId});

/// A record and its kind.
typedef CoverOwnerRef = ({CoverOwner owner, String ownerId});

/// The photo [CoverRef.mediaId] when it may stand for the record, else null.
/// Every cover read is as the current profile sees it: another profile's
/// photo the trip or site page hides is no cover here either.
///
/// Keyed by the id the caller holds, so a new choice is a new key.
final coverMediaProvider = FutureProvider.autoDispose
    .family<MediaItem?, CoverRef>((ref, key) async {
      final repository = ref.watch(coverPhotoRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      final viewerId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repository.coverFor(
        key.owner,
        key.ownerId,
        key.mediaId,
        viewerId: viewerId,
      );
    });

/// The photos that may stand for a record, newest first, for the chooser:
/// those the current profile sees.
final coverCandidatesProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, CoverOwnerRef>((ref, key) async {
      final repository = ref.watch(coverPhotoRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      final viewerId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repository.candidates(key.owner, key.ownerId, viewerId: viewerId);
    });

/// The few photos a trip with no chosen cover may show, best first (issue
/// #6062), as the current profile sees them. A failed read is logged and
/// gives none: the photo is decoration, and the header does without.
final automaticTripCoversProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, String>((ref, tripId) async {
      try {
        final repository = ref.watch(coverPhotoRepositoryProvider);
        ref.invalidateSelfWhen(repository.watchTripCoverChanges());
        final viewerId = await ref.watch(
          validatedCurrentDiverIdProvider.future,
        );
        return await repository.automaticTripCovers(tripId, viewerId: viewerId);
      } catch (e, stackTrace) {
        _log.error(
          'Could not read an automatic cover for trip $tripId',
          error: e,
          stackTrace: stackTrace,
        );
        return const [];
      }
    });

/// A trip and the profile looking at it. Each profile has a shortlist of its
/// own, so what failed in one says nothing about another's.
typedef TripViewerRef = ({String tripId, String? viewerId});

/// The automatic photos each trip's header could not draw this session, by
/// trip and profile. A list of its own, not the dive cards'
/// [failedCardPhotosProvider]: the header draws the original, and a card's
/// thumbnail may be here when the original is not.
final failedAutomaticCoversProvider =
    StateNotifierProvider.family<
      FailedCardPhotosNotifier,
      Set<String>,
      TripViewerRef
    >((ref, key) => FailedCardPhotosNotifier());

/// The first of [automaticTripCoversProvider]'s photos this device has not
/// failed to draw this session, or null for none (also while loading).
///
/// None either once [CardPhotoTuning.maxPhotoAttempts] of the trip's failed
/// for this profile. Counted over the session, not in the list: a photo found
/// missing elsewhere is flagged so, and the list read again without it brings
/// in another, so a trip whose files are all gone would otherwise try every
/// one.
final automaticTripCoverProvider = Provider.autoDispose
    .family<MediaItem?, String>((ref, tripId) {
      final photos = ref.watch(automaticTripCoversProvider(tripId)).value;
      if (photos == null || photos.isEmpty) return null;
      final viewerId = ref.watch(validatedCurrentDiverIdProvider).value;
      final failed = ref.watch(
        failedAutomaticCoversProvider((tripId: tripId, viewerId: viewerId)),
      );
      if (failed.length >= CardPhotoTuning.maxPhotoAttempts) return null;
      return photos.where((photo) => !failed.contains(photo.id)).firstOrNull;
    });

/// Every record of a kind with a cover that passes the rule, read in one
/// query for a whole list, as the card photo it draws.
final coverPhotosByOwnerProvider =
    FutureProvider.family<Map<String, CardPhoto>, CoverOwner>((
      ref,
      owner,
    ) async {
      final repository = ref.watch(coverPhotoRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      final viewerId = await ref.watch(validatedCurrentDiverIdProvider.future);
      final covers = await repository.validCovers(owner, viewerId: viewerId);
      return {
        for (final entry in covers.entries)
          entry.key: CardPhoto(mediaId: entry.value),
      };
    });

/// The cover behind one record's detailed list card, or null (also while
/// loading). Watches only this record's entry, so a refresh that leaves it
/// unchanged does not rebuild the card.
///
/// Null too once the card failed to draw it (a video with no poster frame
/// here, a missing file), so the card falls back to its other photos, map or
/// colour rather than staying blank under a cover's colours (issue #5767).
final coverCardPhotoProvider = Provider.family<CardPhoto?, CoverOwnerRef>((
  ref,
  key,
) {
  final cover = ref.watch(
    coverPhotosByOwnerProvider(
      key.owner,
    ).select((async) => async.value?[key.ownerId]),
  );
  if (cover == null) return null;
  final failed = ref.watch(
    failedCardPhotosProvider.select((ids) => ids.contains(cover.mediaId)),
  );
  return failed ? null : cover;
});
