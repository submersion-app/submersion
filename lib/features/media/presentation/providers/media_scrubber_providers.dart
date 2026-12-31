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

/// Every row the Library shows, in its order, for the Library's scrubber
/// (issue #5449).
///
/// Refetched on every library change tick, and for each new notifier, which
/// covers diver, filter, sort and view changes. Empty for a library under
/// [mediaScrubberMinEntries] photos with none left to load, and until the
/// first page has landed (revision 0).
final mediaScrubberIndexProvider =
    FutureProvider.autoDispose<MediaScrubberIndex>((ref) async {
      // Only whether an index is wanted, and for which notifier: a reload of
      // the same notifier follows a change tick, which refetches below, so
      // watching each new revision too would read the index twice a change.
      final notifier = ref.watch(mediaLibraryNotifierProvider.notifier);
      final wanted = ref.watch(
        mediaLibraryNotifierProvider.select(
          (s) =>
              s.revision != 0 &&
              (s.hasMore || s.entries.length >= mediaScrubberMinEntries),
        ),
      );
      if (!wanted) {
        return MediaScrubberIndex(entries: const [], source: notifier);
      }
      final diverId = ref.read(currentDiverIdProvider);
      final filter = ref.read(mediaLibraryFilterProvider);
      final sort = ref.read(mediaLibrarySortProvider);
      final grouping = mediaLibraryEffectiveGrouping(ref);
      final repo = ref.read(mediaLibraryRepositoryProvider);
      // The index lists the whole library, not just the loaded rows the
      // revision follows: a change past them (an older photo imported, a
      // favourite set far down) must refetch it too. The runner keeps a burst
      // of ticks to at most two reads.
      ref.invalidateSelfWhen(repo.watchLibraryChanges());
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
