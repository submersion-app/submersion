import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

const _log = LoggerService('BuddyTaggedPhoto');

/// A photo to make a profile photo from, and the part of it to open the crop
/// on: normalised 0 to 1 against the photo as it is seen, null for its middle.
typedef TaggedPhoto = ({Uint8List bytes, Rect? startFrame});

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
/// the buddy is tagged by; null when it cannot be had on this device.
///
/// A function rather than a future of its own: a download outlasts an
/// auto-disposed provider that nothing listens to.
final buddyTaggedPhotoReaderProvider =
    Provider<Future<TaggedPhoto?> Function(String buddyId, MediaItem item)>(
      (ref) => (buddyId, item) async {
        try {
          final bytes =
              (await readMediaBytes(ref, item)).bytes ??
              await _downloaded(ref, item);
          if (bytes == null) return null;
          return (
            bytes: bytes,
            startFrame: await _boxOf(ref, buddyId, item.id),
          );
        } on Object catch (e, st) {
          _log.warning(
            'Tagged photo ${item.id} not read',
            error: e,
            stackTrace: st,
          );
          return null;
        }
      },
    );

/// A photo linked by web address, which [readMediaBytes] leaves alone.
Future<Uint8List?> _downloaded(Ref ref, MediaItem item) async {
  final source = await ref
      .read(mediaSourceResolverRegistryProvider)
      .resolverFor(item.sourceType)
      .resolve(item);
  return source is NetworkData
      ? await fetchInventoryPhoto(
          ref.read(networkUrlResolverProvider),
          source.url,
        )
      : null;
}

Future<Rect?> _boxOf(Ref ref, String buddyId, String mediaId) async {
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
  return null;
}
