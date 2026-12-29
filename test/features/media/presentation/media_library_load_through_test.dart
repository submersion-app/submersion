import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_library_sort.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';

/// A scrubber drop past the loaded photos loads through the dropped one,
/// and the library's revision tells the scrubber index when to refetch
/// (issue #5449).
final _when = DateTime(2026, 6, 1);

MediaLibraryEntry _entry(String id) => MediaLibraryEntry(
  item: MediaItem(
    id: id,
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.localFile,
    filePath: id,
    takenAt: _when,
    createdAt: _when,
    updatedAt: _when,
  ),
);

/// The library of [count] rows `r0`, `r1`, ... in page order.
class _Library {
  _Library(this.count);
  int count;
  String? renamedFirst;

  List<MediaLibraryEntry> rows(int from, int limit) {
    final end = (from + limit).clamp(0, count);
    return [
      for (var i = from; i < end; i++)
        _entry(i == 0 && renamedFirst != null ? renamedFirst! : 'r$i'),
    ];
  }
}

class _Read {
  _Read(this.after, this.limit);
  final MediaLibraryCursor? after;
  final int limit;
  final reply = Completer<void>();
}

class _FakeRepo implements MediaLibraryRepository {
  _FakeRepo(this.library);

  final _Library library;
  final reads = <_Read>[];
  final changes = StreamController<void>.broadcast();

  /// When set, each read waits for its own `reply` before answering.
  bool gated = false;

  /// When set, the next read fails.
  bool failNext = false;

  @override
  Future<MediaLibraryPageResult> getPage({
    required String? diverId,
    MediaLibraryFilter filter = MediaLibraryFilter.none,
    SortState<MediaSortField> sort = kDefaultMediaSort,
    MediaLibraryGrouping grouping = MediaLibraryGrouping.none,
    MediaLibraryCursor? after,
    int limit = MediaLibraryRepository.pageSize,
  }) async {
    final read = _Read(after, limit);
    reads.add(read);
    if (gated) await read.reply.future;
    if (failNext) {
      failNext = false;
      throw StateError('read failed');
    }
    final from = after == null ? 0 : int.parse(after.id.substring(1)) + 1;
    final rows = library.rows(from, limit);
    final more = from + limit < library.count;
    return MediaLibraryPageResult(
      entries: rows,
      nextCursor: more && rows.isNotEmpty
          ? MediaLibraryCursor(sortKey: 0, id: 'r${from + rows.length - 1}')
          : null,
    );
  }

  @override
  Stream<void> watchLibraryChanges() => changes.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const pageSize = MediaLibraryRepository.pageSize;

  late _Library library;
  late _FakeRepo repo;
  late MediaLibraryNotifier notifier;

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> start(int count) async {
    library = _Library(count);
    repo = _FakeRepo(library);
    notifier = MediaLibraryNotifier(
      repo,
      'd1',
      MediaLibraryFilter.none,
      kDefaultMediaSort,
    );
    addTearDown(repo.changes.close);
    addTearDown(notifier.dispose);
    await settle();
    await settle();
  }

  test(
    'loadThrough reads through the target plus a page, in one read',
    () async {
      await start(400);
      expect(notifier.state.entries, hasLength(pageSize));
      repo.reads.clear();

      final loaded = await notifier.loadThrough('r150', targetIndex: 150);

      expect(loaded, isTrue);
      expect(repo.reads, hasLength(1));
      expect(repo.reads.single.limit, 151 - pageSize + pageSize);
      expect(repo.reads.single.after?.id, 'r${pageSize - 1}');
      expect(notifier.state.entries.map((e) => e.item.id), contains('r150'));
    },
  );

  test('loadThrough of a loaded row reads nothing', () async {
    await start(400);
    repo.reads.clear();
    expect(await notifier.loadThrough('r10', targetIndex: 10), isTrue);
    expect(repo.reads, isEmpty);
  });

  test('loadThrough of a row the library no longer holds says so', () async {
    await start(400);
    expect(await notifier.loadThrough('gone', targetIndex: 200), isFalse);
  });

  test('loadThrough waits behind a running loadMore', () async {
    await start(400);
    repo
      ..reads.clear()
      ..gated = true;
    unawaited(notifier.loadMore());
    final through = notifier.loadThrough('r300', targetIndex: 300);
    await settle();
    // Only loadMore's read has started.
    expect(repo.reads, hasLength(1));
    repo.reads.single.reply.complete();
    await settle();
    await settle();
    expect(repo.reads, hasLength(2));
    expect(repo.reads[1].after?.id, 'r${2 * pageSize - 1}');
    repo.reads[1].reply.complete();
    expect(await through, isTrue);
  });

  test('a loadMore queued behind loadThrough keeps its guard', () async {
    await start(400);
    repo
      ..reads.clear()
      ..gated = true;
    final through = notifier.loadThrough('r150', targetIndex: 150);
    await settle();
    expect(repo.reads, hasLength(1));

    // The list reaches its loaded end while the scrubber's read runs.
    unawaited(notifier.loadMore());
    expect(notifier.state.isLoadingMore, isTrue);

    repo.reads.single.reply.complete();
    expect(await through, isTrue);
    // The queued page has not run yet, so its guard still holds and a
    // second scroll notification queues nothing more.
    expect(notifier.state.isLoadingMore, isTrue);
    unawaited(notifier.loadMore());
    await settle();
    expect(repo.reads, hasLength(2));

    repo.reads[1].reply.complete();
    await settle();
    await settle();
    expect(notifier.state.isLoadingMore, isFalse);
    expect(repo.reads, hasLength(2));
  });

  test(
    'the revision changes when a reload changes the rows, and only then',
    () async {
      await start(400);
      final first = notifier.state.revision;
      expect(first, isNonZero);

      await notifier.loadMore();
      expect(notifier.state.revision, first);

      // A change that alters nothing on screen.
      repo.changes.add(null);
      await settle();
      await settle();
      expect(notifier.state.revision, first);

      library.renamedFirst = 'renamed';
      repo.changes.add(null);
      await settle();
      await settle();
      expect(notifier.state.revision, isNot(first));
    },
  );

  test('a new notifier never repeats an old one\'s revision', () async {
    await start(400);
    final old = notifier.state.revision;
    await start(400);
    expect(notifier.state.revision, isNot(old));
  });

  test('a reload that only clears a read error keeps the revision', () async {
    await start(400);
    final first = notifier.state.revision;

    repo.failNext = true;
    repo.changes.add(null);
    await settle();
    await settle();
    expect(notifier.state.error, isNotNull);

    repo.changes.add(null);
    await settle();
    await settle();
    expect(notifier.state.error, isNull);
    expect(notifier.state.revision, first);
  });
}
