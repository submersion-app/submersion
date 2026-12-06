import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/dive_media_scope.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';

/// The "Media from dives" reads for any [DiveMediaScope] (issue #1744): a
/// dive center's, beside the site's own providers in
/// `site_media_providers.dart`, which take the same ticks for the same
/// reasons.

/// How many media items the dives in the scope hold: all a page needs to
/// decide whether to show the card and to title it. Which dives belong to
/// the scope is a dives-table read, so it takes the dives tick as well.
final mediaCountFromDivesProvider = FutureProvider.family<int, DiveMediaScope>((
  ref,
  scope,
) async {
  final repository = ref.watch(siteDiveMediaRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchCountChanges());
  ref.invalidateSelfWhen(ref.watch(diveRepositoryProvider).watchDivesChanges());
  return repository.countMediaFromDives(scope);
});

/// Every media item from the dives in the scope, chronological, for the
/// card's Show all rows and the viewer. Read only while one of them is
/// open.
final flatMediaFromDivesProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, DiveMediaScope>((ref, scope) async {
      ref.invalidateSelfWhen(
        ref.watch(mediaRepositoryProvider).watchMediaChanges(),
      );
      ref.invalidateSelfWhen(
        ref.watch(diveRepositoryProvider).watchDivesChanges(),
      );
      return ref
          .watch(siteDiveMediaRepositoryProvider)
          .getMediaFromDives(scope);
    });

/// The newest [kSiteDivePhotoStripLimit] media items from the dives in the
/// scope, for the card's strip: a capped read, so a center with thousands
/// of dives never loads them all to open its page.
final recentMediaFromDivesProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, DiveMediaScope>((ref, scope) async {
      ref.invalidateSelfWhen(
        ref.watch(mediaRepositoryProvider).watchMediaChanges(),
      );
      ref.invalidateSelfWhen(
        ref.watch(diveRepositoryProvider).watchDivesChanges(),
      );
      return ref
          .watch(siteDiveMediaRepositoryProvider)
          .getRecentMediaFromDives(scope, limit: kSiteDivePhotoStripLimit);
    });
