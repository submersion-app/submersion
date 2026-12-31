import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;

import 'package:equatable/equatable.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_library_sort_provider.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';

/// Library browse presentations. Values are persisted by name via the app
/// settings key-value store; an unknown stored name falls back to [grid],
/// which is what makes adding a value here migration-free.
enum MediaLibraryViewMode {
  grid,
  byDive,
  timeline,
  map;

  /// How this mode's library pages are ordered before the sort (issue
  /// #4268). The grouped modes group what they load, so their pages must
  /// hold each group in one run.
  MediaLibraryGrouping get grouping => switch (this) {
    MediaLibraryViewMode.byDive => MediaLibraryGrouping.dive,
    MediaLibraryViewMode.timeline => MediaLibraryGrouping.day,
    MediaLibraryViewMode.grid ||
    MediaLibraryViewMode.map => MediaLibraryGrouping.none,
  };
}

final mediaLibraryRepositoryProvider = Provider<MediaLibraryRepository>((ref) {
  return MediaLibraryRepository();
});

/// The active library filter. Writing this rebuilds
/// [mediaLibraryNotifierProvider], which reloads page one — deliberately
/// coarse (no per-row patching) per the Media section spec.
final mediaLibraryFilterProvider = StateProvider<MediaLibraryFilter>(
  (ref) => MediaLibraryFilter.none,
);

/// Species available in the current gallery scope. The species facet itself
/// is excluded so the selected option remains clearable.
final mediaLibrarySpeciesOptionsProvider = FutureProvider<List<String>>((
  ref,
) async {
  final repository = ref.watch(mediaLibraryRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref
      .watch(mediaLibraryFilterProvider)
      .copyWith(speciesId: null, noSpecies: false);
  ref.invalidateSelfWhen(repository.watchLibraryChanges());
  return repository.speciesIdsInScope(diverId: diverId, filter: filter);
});

/// Persisted view mode for the library (grid / by dive / timeline / map).
final mediaLibraryViewModeProvider =
    StateNotifierProvider<MediaLibraryViewModeNotifier, MediaLibraryViewMode>((
      ref,
    ) {
      return MediaLibraryViewModeNotifier(
        ref.watch(appSettingsRepositoryProvider),
      );
    });

class MediaLibraryViewModeNotifier extends StateNotifier<MediaLibraryViewMode> {
  MediaLibraryViewModeNotifier(this._settings)
    : super(MediaLibraryViewMode.grid) {
    logFailure(_prime(), MediaLibraryViewModeNotifier, 'prime');
  }

  static const String _settingKey = 'media_library_view_mode';
  final AppSettingsRepository _settings;

  Future<void> _prime() async {
    final raw = await _settings.getRawSetting(_settingKey);
    if (!mounted || raw == null) return;
    for (final mode in MediaLibraryViewMode.values) {
      if (mode.name == raw) {
        state = mode;
        return;
      }
    }
  }

  Future<void> setMode(MediaLibraryViewMode mode) async {
    state = mode;
    await _settings.setRawSetting(_settingKey, mode.name);
  }
}

/// The last revision handed out, shared by every notifier so a new filter,
/// sort or diver never repeats an old revision.
int _lastLibraryRevision = 0;

/// Accumulated library pages plus load status.
class MediaLibraryState extends Equatable {
  const MediaLibraryState({
    this.entries = const [],
    this.nextCursor,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.revision = 0,
  });

  final List<MediaLibraryEntry> entries;
  final MediaLibraryCursor? nextCursor;

  /// First page in flight (entries are stale or empty).
  final bool isLoading;

  /// A subsequent page in flight (entries are valid and growing).
  final bool isLoadingMore;

  final Object? error;

  /// Changes whenever a reload from the top changes the rows, and only then:
  /// the scrubber index refetches on it (issue #5449). Pages appended below
  /// keep it, since they change no row the index already lists.
  final int revision;

  bool get hasMore => nextCursor != null;

  MediaLibraryState copyWith({
    List<MediaLibraryEntry>? entries,
    MediaLibraryCursor? nextCursor,
    bool? isLoading,
    bool? isLoadingMore,
    Object? error,
    int? revision,
  }) {
    return MediaLibraryState(
      entries: entries ?? this.entries,
      nextCursor: nextCursor ?? this.nextCursor,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error ?? this.error,
      revision: revision ?? this.revision,
    );
  }

  @override
  List<Object?> get props => [
    entries,
    nextCursor,
    isLoading,
    isLoadingMore,
    error,
    revision,
  ];
}

/// Paged library notifier. Rebuilt whenever the filter, sort, active diver
/// or page grouping changes; re-reads the rows it has loaded whenever a table
/// behind them changes.
///
/// The grouping is selected from the view mode and narrowed by the sort, so
/// moving between modes whose pages are ordered alike keeps the loaded rows:
/// Grid and Map always, and Timeline too under a date sort.
/// [MediaLibraryGrouping.forSort] says which.
final mediaLibraryNotifierProvider =
    StateNotifierProvider<MediaLibraryNotifier, MediaLibraryState>((ref) {
      final repo = ref.watch(mediaLibraryRepositoryProvider);
      final diverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(mediaLibraryFilterProvider);
      final sort = ref.watch(mediaLibrarySortProvider);
      final grouping = ref.watch(
        mediaLibraryViewModeProvider.select(
          (mode) => mode.grouping.forSort(sort.field),
        ),
      );
      return MediaLibraryNotifier(
        repo,
        diverId,
        filter,
        sort,
        grouping: grouping,
      );
    });

/// Every row the Library's query matches, read past the loaded pages, for
/// Select All and Ctrl/Cmd-A (issue #5022).
///
/// Takes the container, not a widget's ref, so a widget gone by the time the
/// read finishes cannot fail it. The ids come from the notifier that did the
/// reading: a filter or sort changed meanwhile builds a new one whose first
/// page may not be in yet, and checking "all" of its empty rows would clear
/// the diver's checks. The old query's ids are pruned once the new rows land.
/// Null when a read failed and some rows are still missing.
Future<List<String>?> loadAllLibraryIds(ProviderContainer container) async {
  final state = container.read(mediaLibraryNotifierProvider);
  // Page one of a new filter or sort is still queued: it has no cursor yet,
  // but the rows it brings are part of "all", and loadRest waits for them.
  if (!state.hasMore && !state.isLoading) {
    return [for (final entry in state.entries) entry.item.id];
  }
  return container.read(mediaLibraryNotifierProvider.notifier).loadRest();
}

class MediaLibraryNotifier extends StateNotifier<MediaLibraryState> {
  MediaLibraryNotifier(
    this._repo,
    this._diverId,
    this._filter,
    this._sort, {
    MediaLibraryGrouping grouping = MediaLibraryGrouping.none,
  }) : _grouping = grouping,
       super(const MediaLibraryState()) {
    _changesSub = _repo.watchLibraryChanges().listen(
      (_) => _refreshAfterChange(),
    );
    loadFirstPage();
  }

  final MediaLibraryRepository _repo;
  final String? _diverId;
  final MediaLibraryFilter _filter;
  final SortState<MediaSortField> _sort;
  final MediaLibraryGrouping _grouping;
  StreamSubscription<void>? _changesSub;

  /// Serializes every read that rewrites the loaded rows.
  ///
  /// Left to overlap, whichever read finished last would decide what is on
  /// screen, not whichever started last, and a page could land on rows a
  /// reload had just replaced. One at a time, each read starts from a state
  /// that is still current when it writes, and a read that may have missed a
  /// write always has another behind it. This is the whole policy: the query
  /// cannot change under a read, because a new filter, sort, diver or
  /// grouping builds a new notifier.
  Future<void> _pagingQueue = Future<void>.value();

  /// A refresh is queued and has not started reading. Any change landing now
  /// joins it, since it will see that change anyway.
  bool _refreshQueued = false;

  /// Runs [op] after every read queued before it.
  ///
  /// The returned future carries [op]'s own error; the queue keeps a swallowed
  /// copy so one failed read cannot wedge every read after it.
  Future<void> _enqueuePaging(Future<void> Function() op) {
    final next = _pagingQueue.then((_) => op());
    _pagingQueue = next.catchError((_) {});
    return next;
  }

  /// Reads page one, or every loaded row once there are more than a page.
  ///
  /// [MediaLibraryState.isLoading] goes up now, not when the queue gets here:
  /// the view's first build reads it straight after the constructor, and
  /// would show the empty-library text in the meantime.
  Future<void> loadFirstPage() {
    state = state.copyWith(isLoading: true);
    return _enqueuePaging(_reloadLoadedRows);
  }

  /// A write landed. However long a burst of them lasts, at most one read
  /// runs and one waits behind it.
  void _refreshAfterChange() {
    if (_refreshQueued) return;
    _refreshQueued = true;
    _enqueuePaging(() {
      _refreshQueued = false;
      return _reloadLoadedRows();
    });
  }

  /// Re-reads every loaded row from the top, in one query.
  ///
  /// As many rows as are loaded, not page one. Shrinking to page one on every
  /// write threw away the rows the diver had scrolled past, their place in the
  /// list and any selection among them. This read still drops rows that were
  /// deleted or stopped matching and takes in new ones, and it leaves the
  /// cursor on its own last row, so [loadMore] carries on with no gap. A
  /// library read to its end asks for a page more: a new row would otherwise
  /// push the oldest out with nothing to bring it back, and nothing starts a
  /// load until the next scroll.
  ///
  /// The rows stay on screen meanwhile. Emptying them would trip the view's
  /// first-load spinner, which replaces the whole grid and so disposes every
  /// tile, and each tile re-resolves from initState when it remounts. Kept
  /// mounted, a tile re-resolves only if its own row changed, since
  /// MediaItemView compares items by value.
  Future<void> _reloadLoadedRows() async {
    // Queued work can reach its turn after the notifier is gone, and writing
    // state on a disposed StateNotifier throws.
    if (!mounted) return;
    final loaded = state.entries.length;
    try {
      final page = await _repo.getPage(
        diverId: _diverId,
        filter: _filter,
        sort: _sort,
        grouping: _grouping,
        limit: state.hasMore
            ? loaded
            : loaded + MediaLibraryRepository.pageSize,
      );
      if (!mounted) return;
      // isLoadingMore is read here, not before the await: [loadMore] raises it
      // at once and queues its read behind this one.
      final next = MediaLibraryState(
        entries: page.entries,
        nextCursor: page.nextCursor,
        isLoadingMore: state.isLoadingMore,
        revision: state.revision,
      );
      // Most writes change nothing here (an upload stamp on a row off this
      // filter, a trip rename). Writing anyway rebuilds the view and regroups
      // every loaded row.
      // The rows are compared once, so a tick costs one pass over them.
      final rowsChanged =
          !listEquals(next.entries, state.entries) ||
          next.nextCursor != state.nextCursor;
      if (rowsChanged) {
        state = next.copyWith(revision: ++_lastLibraryRevision);
      } else if (state.isLoading || state.error != null) {
        // Same rows: only the first-load flag or a failed read's error
        // clears.
        state = next;
      }
    } catch (e) {
      if (!mounted) return;
      // The rows are still the best answer there is: a failed read says
      // nothing about them, and with none the view reads as an empty library.
      state = MediaLibraryState(
        entries: state.entries,
        nextCursor: state.nextCursor,
        isLoadingMore: state.isLoadingMore,
        error: e,
        revision: state.revision,
      );
    }
  }

  Future<void> loadMore() {
    // Cheap pre-check so a burst of scroll notifications cannot queue the same
    // page a hundred times. The queued read decides for real, since a reload
    // ahead of it may have moved the cursor.
    if (state.nextCursor == null || state.isLoadingMore) {
      return Future<void>.value();
    }
    state = state.copyWith(isLoadingMore: true);
    return _enqueuePaging(_loadNextPage);
  }

  Future<void> _loadNextPage() async {
    if (!mounted) return;
    final cursor = state.nextCursor;
    if (cursor == null) {
      // A reload ahead of this one reached the end of the library.
      state = state.copyWith(isLoadingMore: false);
      return;
    }
    await _appendAfter(cursor, limit: MediaLibraryRepository.pageSize);
  }

  /// Reads every row past the loaded ones, for Select All (issue #5022).
  ///
  /// Each read asks for twice the last, so a library of thousands takes a
  /// handful of reads rather than one per page. A failed read stops here
  /// with the rows it has, as a failed [loadMore] does.
  ///
  /// Returns the ids of the rows loaded once it is done, which are this
  /// notifier's even if it has since been disposed, or null when a read
  /// failed and rows are still missing.
  Future<List<String>?> loadRest() async {
    List<String>? ids = _loadedIds();
    await _enqueuePaging(() async {
      var limit = MediaLibraryRepository.pageSize;
      while (mounted) {
        final cursor = state.nextCursor;
        if (cursor == null) break;
        final appended = await _appendAfter(
          cursor,
          limit: limit,
          keepLoadingMore: true,
        );
        if (!appended) {
          ids = null;
          return;
        }
        limit *= 2;
      }
      if (mounted) ids = _loadedIds();
    });
    return ids;
  }

  /// Loads rows through [id], which the scrubber index lists at
  /// [targetIndex], for a scrubber drop past the loaded rows (issue #5449).
  ///
  /// One read, queued behind every read before it: through the target and a
  /// page past it, so the rows below the landed photo are there too. Says
  /// whether [id] is loaded once it is done; false for a row the library no
  /// longer holds where the index put it, or a failed read.
  Future<bool> loadThrough(String id, {required int targetIndex}) async {
    bool holds() => state.entries.any((e) => e.item.id == id);
    if (holds()) return true;
    var loaded = false;
    await _enqueuePaging(() async {
      if (!mounted) return;
      if (holds()) {
        loaded = true;
        return;
      }
      final cursor = state.nextCursor;
      final missing = targetIndex + 1 - state.entries.length;
      if (cursor == null || missing <= 0) return;
      final appended = await _appendAfter(
        cursor,
        limit: missing + MediaLibraryRepository.pageSize,
        keepLoadingMore: true,
      );
      loaded = appended && mounted && holds();
    });
    return loaded;
  }

  List<String> _loadedIds() => [
    for (final entry in state.entries) entry.item.id,
  ];

  /// Appends up to [limit] rows after [cursor], reporting whether the read
  /// worked.
  ///
  /// [keepLoadingMore] leaves the spinner flag of a [loadMore] queued behind
  /// this read, which clears it on its own turn.
  Future<bool> _appendAfter(
    MediaLibraryCursor cursor, {
    required int limit,
    bool keepLoadingMore = false,
  }) async {
    try {
      final page = await _repo.getPage(
        diverId: _diverId,
        filter: _filter,
        sort: _sort,
        grouping: _grouping,
        after: cursor,
        limit: limit,
      );
      if (!mounted) return false;
      // A write can move a loaded row past the cursor (hashing a row sets its
      // size); the refresh that write ticks has not landed yet. Appending by
      // id keeps the row from showing twice until it does.
      final loaded = state.entries.map((e) => e.item.id).toSet();
      state = MediaLibraryState(
        entries: [
          ...state.entries,
          ...page.entries.where((e) => !loaded.contains(e.item.id)),
        ],
        nextCursor: page.nextCursor,
        isLoadingMore: keepLoadingMore && state.isLoadingMore,
        revision: state.revision,
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = MediaLibraryState(
        entries: state.entries,
        nextCursor: cursor,
        isLoadingMore: keepLoadingMore && state.isLoadingMore,
        error: e,
        revision: state.revision,
      );
      return false;
    }
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _changesSub = null;
    super.dispose();
  }
}

/// Missing-files count for the Library badge and the Missing files chip.
final missingCountProvider = FutureProvider<int>((ref) async {
  final repo = ref.watch(mediaLibraryRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchMediaChanges());
  return repo.countMissing();
});

/// Counts per source type, for the Sources section's browse list and the
/// filter sheet's Source row. Types with no rows are left out.
final sourceCountsProvider = FutureProvider<Map<MediaSourceType, int>>((
  ref,
) async {
  final repo = ref.watch(mediaLibraryRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchMediaChanges());
  return repo.countBySourceType();
});

/// Of the rows currently shown by the Missing filter, how many sit on
/// unmounted volumes (informational: those are offline, not broken, and
/// the repair wizard skips them). One probe per mount root per pass; a
/// fresh probe each time the provider recomputes, so remounting is picked
/// up.
///
/// Only the repair banner watches this, and the banner is only mounted
/// while the Missing files facet is active. autoDispose tears the provider
/// down when the banner goes, and the facet check below means the volume
/// probes never run against a page the facet is not filtering.
final missingOfflineCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final health = ref.watch(mediaLibraryFilterProvider.select((f) => f.health));
  if (health != MediaHealthFilter.missing) return 0;
  final state = ref.watch(mediaLibraryNotifierProvider);
  final isOnline = VolumeStatus().newPassProbe();
  var offline = 0;
  for (final entry in state.entries) {
    if (!entry.item.isOrphaned) continue;
    final path = entry.item.localPath ?? entry.item.filePath;
    if (path == null || path.isEmpty) continue;
    if (!await isOnline(path)) offline++;
  }
  return offline;
});
