import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';

/// The repository for a dive center's own photos (issue #1744).
final diveCenterMediaRepositoryProvider = Provider<DiveCenterMediaRepository>(
  (ref) => DiveCenterMediaRepository(),
);

/// A dive center's own photos and videos, oldest first, refreshed on any
/// media change.
final mediaForDiveCenterProvider =
    FutureProvider.family<List<MediaItem>, String>((ref, centerId) async {
      ref.invalidateSelfWhen(
        ref.watch(mediaRepositoryProvider).watchMediaChanges(),
      );
      return ref
          .watch(diveCenterMediaRepositoryProvider)
          .getMediaForDiveCenter(centerId);
    });
