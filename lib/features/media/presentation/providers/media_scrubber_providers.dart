import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/presentation/helpers/latest_only_runner.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_library_sort_provider.dart';

/// Fewer photos than this, with none left to load, barely fill three phone
/// screens, so the Library fetches no index and shows no scrubber.
const mediaScrubberMinEntries = 40;

/// The Library's scrubber index and the library notifier it was read for.
class MediaScrubberIndex {
  const MediaScrubberIndex({required this.entries, required this.source});

  final List<MediaScrubberEntry> entries;

  /// The notifier whose query these entries list. A new diver, filter, sort
  /// or grouping builds a new notifier, so matching it is matching the
  /// query.
  final MediaLibraryNotifier? source;

  /// Whether these entries are [notifier]'s order. A refetch for the same
  /// notifier keeps the order, so the old index stays usable until the new
  /// one lands.
  bool builtFor(MediaLibraryNotifier notifier) => identical(source, notifier);
}

/// The grouping the Library's pages are ordered by now.
MediaLibraryGrouping mediaLibraryEffectiveGrouping(Ref ref) {
  final sort = ref.read(mediaLibrarySortProvider);
  return ref.read(mediaLibraryViewModeProvider).grouping.forSort(sort.field);
}

/// One index read at a time for the whole app: a long import ticks the
/// library over and over, and each tick must not start another full read.
final mediaScrubberIndexRunnerProvider =
    Provider<LatestOnlyRunner<MediaScrubberIndex>>(
      (ref) => LatestOnlyRunner<MediaScrubberIndex>(),
    );

// no-tick: refetches on every library reload via the library's revision,
// which follows the library's own change ticks.
/// Every row the Library shows, in its order, for the Library's scrubber
/// (issue #5449).
///
/// Refetched whenever a reload from the top changes the rows, which already
/// covers diver, filter, sort and view changes (each builds a new notifier)
/// and the library's table ticks. Empty for a library under
/// [mediaScrubberMinEntries] photos with none left to load, and until the
/// first page has landed (revision 0).
final mediaScrubberIndexProvider =
    FutureProvider.autoDispose<MediaScrubberIndex>((ref) async {
      final revision = ref.watch(
        mediaLibraryNotifierProvider.select(
          (s) =>
              s.revision != 0 &&
                  (s.hasMore || s.entries.length >= mediaScrubberMinEntries)
              ? s.revision
              : null,
        ),
      );
      final notifier = ref.read(mediaLibraryNotifierProvider.notifier);
      if (revision == null) {
        return MediaScrubberIndex(entries: const [], source: notifier);
      }
      final diverId = ref.read(currentDiverIdProvider);
      final filter = ref.read(mediaLibraryFilterProvider);
      final sort = ref.read(mediaLibrarySortProvider);
      final grouping = mediaLibraryEffectiveGrouping(ref);
      final repo = ref.read(mediaLibraryRepositoryProvider);
      return ref
          .read(mediaScrubberIndexRunnerProvider)
          .run(
            () async => MediaScrubberIndex(
              entries: await repo.getScrubberIndex(
                diverId: diverId,
                filter: filter,
                sort: sort,
                grouping: grouping,
              ),
              source: notifier,
            ),
          );
    });
