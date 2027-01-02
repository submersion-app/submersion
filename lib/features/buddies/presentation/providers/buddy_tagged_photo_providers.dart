import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/images/platform_image_decoder.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';
import 'package:submersion/features/media/data/services/media_tile_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_sweep_providers.dart';

const _log = LoggerService('BuddyTaggedPhoto');

/// How long a web photo may take to download. Generous, for a large photo on
/// a slow connection: the diver can pick another one or close the sheet
/// meanwhile, and a download given up on starts again from nothing.
const _downloadTimeout = Duration(minutes: 5);

/// A photo to make a profile photo from, and the part of it to open the crop
/// on: normalised 0 to 1 against the photo as it is seen, null for its middle.
typedef TaggedPhoto = ({Uint8List bytes, Rect? startFrame});

/// What reading a tagged photo gave: the photo, or null when it cannot be had
/// on this device. [stillLoading] when that is only for now: its download
/// goes on, and reading it again joins it.
typedef TaggedPhotoRead = ({TaggedPhoto? photo, bool stillLoading});

/// The photos a buddy is tagged in, newest first: what their profile photo
/// can be chosen from (issue #6282). Videos are left out.
final buddyTaggedPhotosProvider = Provider.autoDispose
    .family<AsyncValue<List<MediaItem>>, String>(
      (ref, buddyId) => ref
          .watch(mediaForBuddyProvider(buddyId))
          .whenData(
            (items) => [
              for (final item in items)
                if (item.mediaType == MediaType.photo) item,
            ],
          ),
    );

/// Reads one of [buddyTaggedPhotosProvider]'s photos in full, with the box
/// the buddy is tagged by.
///
/// A function rather than a future of its own: a download outlasts an
/// auto-disposed provider that nothing listens to.
final buddyTaggedPhotoReaderProvider =
    Provider<Future<TaggedPhotoRead> Function(String buddyId, MediaItem item)>(
      (ref) => (buddyId, item) async {
        try {
          // The media store never holds a web photo, so one is not kept
          // waiting for it.
          final onTheWeb =
              item.sourceType == MediaSourceType.networkUrl ||
              item.sourceType == MediaSourceType.manifestEntry;
          var bytes = onTheWeb
              ? null
              : (await readMediaBytes(
                  ref,
                  item,
                  storeWait: ref.read(mediaStoreRuntimeWaitProvider),
                )).bytes;
          var stillLoading = false;
          if (bytes == null) {
            (:bytes, :stillLoading) = await _askedAgain(ref, item);
          }
          if (bytes == null) return (photo: null, stillLoading: stillLoading);
          // The crop reads it the same way, and by then the grid is gone. A
          // damaged photo can still have a tile, from a kept thumbnail.
          if (!await platformCodecReads(bytes)) {
            _log.warning('Tagged photo ${item.id} cannot be decoded');
            return (photo: null, stillLoading: false);
          }
          final startFrame = await _boxOf(ref, buddyId, item.id);
          return (
            photo: (bytes: bytes, startFrame: startFrame),
            stillLoading: false,
          );
        } on Object catch (e, st) {
          _log.warning(
            'Tagged photo ${item.id} not read',
            error: e,
            stackTrace: st,
          );
          return (photo: null, stillLoading: false);
        }
      },
    );

/// What [readMediaBytes] does not give: a photo linked by web address, which
/// it leaves alone; one whose download outlasted its wait, which asking again
/// joins; or another device's, in the media store before its upload stamps
/// have synced. Found the way the photo's tile finds it, so what the grid
/// shows can be picked.
///
/// The media store is asked only if it has started: [readMediaBytes] has
/// waited for it, and one that cannot start never answers.
///
/// A web photo comes from the image cache its tile is drawn from when that
/// holds it: it shows without a connection, so it can be picked without one.
Future<({Uint8List? bytes, bool stillLoading})> _askedAgain(
  Ref ref,
  MediaItem item,
) async {
  final found = await MediaTileResolver(
    registry: ref.read(mediaSourceResolverRegistryProvider),
    remote: () async => ref.read(mediaStoreRuntimeProvider).value?.resolver,
    probeRemote: () async => ref.read(mediaStoreRuntimeProvider).hasValue
        ? await ref.read(mediaStoreProbeResolverProvider.future)
        : null,
    kept: ref.read(keptCopiesLookupProvider).find,
    // Unused at full size.
  ).resolve(item, thumbnail: false, thumbnailTarget: Size.zero);
  // A face cropped from a 512 px stand-in is a blur, and it would be saved
  // and synced as the buddy's photo (issue #5815).
  if (found.libraryThumbnail) return (bytes: null, stillLoading: false);
  final data = found.data;
  final bytes = switch (data) {
    NetworkData(:final url) =>
      await ref.read(cachedNetworkImageBytesProvider)(url) ??
          await fetchInventoryPhoto(
            ref.read(networkUrlResolverProvider),
            url,
            timeout: _downloadTimeout,
          ),
    BytesData(:final bytes) => bytes,
    FileData(:final file) => await file.readAsBytes(),
    UnavailableData() => null,
  };
  return (
    bytes: bytes,
    stillLoading:
        data is UnavailableData && data.kind == UnavailableKind.stillFetching,
  );
}

/// The box [buddyId] is tagged by in [mediaId]. Null when there is none, or
/// it cannot be read: the photo is still theirs to crop.
Future<Rect?> _boxOf(Ref ref, String buddyId, String mediaId) async {
  try {
    final tags = await ref
        .read(mediaPeopleRepositoryProvider)
        .getTagsForMedia(
          mediaId,
          diverId: await ref.read(validatedCurrentDiverIdProvider.future),
        );
    for (final tag in tags) {
      final box = tag.box;
      if (tag.buddyId == buddyId && box != null) {
        return Rect.fromLTWH(box.x, box.y, box.width, box.height);
      }
    }
  } on Object catch (e, st) {
    _log.warning('Tag on photo $mediaId not read', error: e, stackTrace: st);
  }
  return null;
}
