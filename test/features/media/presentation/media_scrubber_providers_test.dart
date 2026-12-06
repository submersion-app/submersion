import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_library_sort.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/latest_only_runner.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_scrubber_providers.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Library's scrubber index refetches on each reload, one read at a
/// time, and names the query it was built for (issue #5449).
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

class _SeededLibraryNotifier extends StateNotifier<MediaLibraryState>
    implements MediaLibraryNotifier {
  _SeededLibraryNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _IndexRepo implements MediaLibraryRepository {
  int reads = 0;
  final changes = StreamController<void>.broadcast();

  @override
  Stream<void> watchLibraryChanges() => changes.stream;

  @override
  Future<List<MediaScrubberEntry>> getScrubberIndex({
    required String? diverId,
    MediaLibraryFilter filter = MediaLibraryFilter.none,
    SortState<MediaSortField> sort = kDefaultMediaSort,
    MediaLibraryGrouping grouping = MediaLibraryGrouping.none,
  }) async {
    reads++;
    return [
      for (var i = 0; i < 100; i++)
        MediaScrubberEntry(id: 'r$i', takenAt: DateTime.utc(2026)),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsRepo extends AppSettingsRepository {
  @override
  Future<String?> getRawSetting(String key) async => null;

  @override
  Future<void> setRawSetting(String key, String value) async {}
}

class _FixedDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _FixedDiverIdNotifier() : super('d1');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('LatestOnlyRunner', () {
    test(
      'a burst starts two fetches, and the late callers share the second',
      () async {
        final runner = LatestOnlyRunner<int>();
        final gate = Completer<void>();
        var started = 0;
        final first = runner.run(() async {
          started++;
          await gate.future;
          return 0;
        });
        final later = [
          for (var i = 1; i <= 9; i++)
            runner.run(() async {
              started++;
              return i;
            }),
        ];
        expect(started, 1);
        gate.complete();
        expect(await first, 0);
        expect(await Future.wait(later), List.filled(9, 9));
        expect(started, 2);
      },
    );

    test('a failed fetch still lets the waiting one run', () async {
      final runner = LatestOnlyRunner<int>();
      final failing = runner.run(() async => throw StateError('read failed'));
      final next = runner.run(() async => 7);
      await expectLater(failing, throwsStateError);
      expect(await next, 7);
    });
  });

  group('mediaScrubberIndexProvider', () {
    late _IndexRepo repo;
    late _SeededLibraryNotifier library;
    late ProviderContainer container;

    void start(MediaLibraryState state) {
      repo = _IndexRepo();
      library = _SeededLibraryNotifier(state);
      container = ProviderContainer(
        overrides: [
          mediaLibraryRepositoryProvider.overrideWithValue(repo),
          mediaLibraryNotifierProvider.overrideWith((ref) => library),
          appSettingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
          currentDiverIdProvider.overrideWith((ref) => _FixedDiverIdNotifier()),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(repo.changes.close);
      container.listen(mediaScrubberIndexProvider, (_, _) {});
    }

    test('a small library with nothing left to load reads no index', () async {
      start(
        MediaLibraryState(
          entries: [for (var i = 0; i < 10; i++) _entry('r$i')],
          revision: 3,
        ),
      );
      final index = await container.read(mediaScrubberIndexProvider.future);
      expect(index.entries, isEmpty);
      expect(repo.reads, 0);
    });

    // A same-notifier reload only follows a change tick, which already
    // refetches the index, so a new revision on its own must not read it
    // again: one change, one read.
    test('a library with more to load reads the index once, and a new '
        'revision alone does not read it again', () async {
      start(
        MediaLibraryState(
          entries: [for (var i = 0; i < 10; i++) _entry('r$i')],
          nextCursor: const MediaLibraryCursor(sortKey: 1, id: 'r9'),
          revision: 3,
        ),
      );
      final index = await container.read(mediaScrubberIndexProvider.future);
      expect(index.entries, hasLength(100));
      expect(repo.reads, 1);

      library.state = library.state.copyWith(revision: 4);
      await container.read(mediaScrubberIndexProvider.future);
      expect(repo.reads, 1);

      // An appended page reads nothing either.
      library.state = library.state.copyWith(
        entries: [for (var i = 0; i < 70; i++) _entry('r$i')],
      );
      await container.read(mediaScrubberIndexProvider.future);
      expect(repo.reads, 1);
    });

    // The index lists the whole library, so a change past the loaded rows
    // (an older photo imported, a favourite set far down) must refetch it
    // although the loaded rows, and so the revision, stay the same.
    test(
      'a library change refetches the index without a new revision',
      () async {
        start(
          MediaLibraryState(
            entries: [for (var i = 0; i < 50; i++) _entry('r$i')],
            nextCursor: const MediaLibraryCursor(sortKey: 1, id: 'r49'),
            revision: 2,
          ),
        );
        await container.read(mediaScrubberIndexProvider.future);
        expect(repo.reads, 1);

        repo.changes.add(null);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await container.read(mediaScrubberIndexProvider.future);
        expect(repo.reads, 2);
      },
    );

    test('the index names the notifier it was read for', () async {
      start(
        MediaLibraryState(
          entries: [for (var i = 0; i < 50; i++) _entry('r$i')],
          revision: 1,
        ),
      );
      final index = await container.read(mediaScrubberIndexProvider.future);
      expect(index.builtFor(library), isTrue);
      expect(
        index.builtFor(_SeededLibraryNotifier(const MediaLibraryState())),
        isFalse,
      );
    });

    test('no index before the first page lands', () async {
      start(
        MediaLibraryState(
          entries: [for (var i = 0; i < 50; i++) _entry('r$i')],
        ),
      );
      final index = await container.read(mediaScrubberIndexProvider.future);
      expect(index.entries, isEmpty);
      expect(repo.reads, 0);
    });
  });
}
