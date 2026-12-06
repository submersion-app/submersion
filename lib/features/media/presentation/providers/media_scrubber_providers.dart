import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/presentation/helpers/latest_only_runner.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_library_sort_provider.dart';

/// Fewer photos than this, with none left to load, barely fill three phone
/// screens, so the Library fetches no index and shows no scrubber.
const mediaScrubberMinEntries = 40;

/// The Library's scrubber index and the query it was built for.
class MediaScrubberIndex {
  const MediaScrubberIndex({
    required this.entries,
    required this.diverId,
    required this.filter,
    required this.sort,
    required this.grouping,
  });

  final List<MediaScrubberEntry> entries;
  final String? diverId;
  final MediaLibraryFilter filter;
  final SortState<MediaSortField> sort;

  /// The grouping the pages are ordered by, as the sort narrows it.
  final MediaLibraryGrouping grouping;

  /// Whether these entries are the Library's order for this query. A
  /// refetch for the same query keeps the order, so the old index stays
  /// usable until the new one lands.
  bool builtFor({
    required String? diverId,
    required MediaLibraryFilter filter,
    required SortState<MediaSortField> sort,
    required MediaLibraryGrouping grouping,
  }) =>
      diverId == this.diverId &&
      filter == this.filter &&
      sort == this.sort &&
      grouping == this.grouping;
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
/// [mediaScrubberMinEntries] photos with none left to load.
final mediaScrubberIndexProvider =
    FutureProvider.autoDispose<MediaScrubberIndex>((ref) async {
      final revision = ref.watch(
        mediaLibraryNotifierProvider.select(
          (s) => s.hasMore || s.entries.length >= mediaScrubberMinEntries
              ? s.revision
              : null,
        ),
      );
      final diverId = ref.read(currentDiverIdProvider);
      final filter = ref.read(mediaLibraryFilterProvider);
      final sort = ref.read(mediaLibrarySortProvider);
      final grouping = mediaLibraryEffectiveGrouping(ref);
      MediaScrubberIndex build(List<MediaScrubberEntry> entries) =>
          MediaScrubberIndex(
            entries: entries,
            diverId: diverId,
            filter: filter,
            sort: sort,
            grouping: grouping,
          );
      if (revision == null) return build(const []);
      final repo = ref.read(mediaLibraryRepositoryProvider);
      return ref
          .read(mediaScrubberIndexRunnerProvider)
          .run(
            () async => build(
              await repo.getScrubberIndex(
                diverId: diverId,
                filter: filter,
                sort: sort,
                grouping: grouping,
              ),
            ),
          );
    });
