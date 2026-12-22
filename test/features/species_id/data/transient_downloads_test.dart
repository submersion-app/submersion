import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/species_id/data/services/transient_download_journal.dart';
import 'package:submersion/features/species_id/data/services/transient_downloads.dart';

/// Downloading for species ID only, and deleting again (issue #5127).
void main() {
  group('holdDownloads', () {
    late Set<String> present;
    late List<String> removed;

    DownloadSpot spot(String name, {bool failsToAsk = false}) => DownloadSpot(
      exists: () async {
        if (failsToAsk) throw StateError('no access');
        return present.contains(name);
      },
      remove: () async {
        removed.add(name);
        present.remove(name);
      },
      key: name,
    );

    late Directory dir;
    late TransientDownloadJournal journal;

    setUp(() async {
      present = {};
      removed = [];
      dir = await Directory.systemTemp.createTemp('transient_journal');
      journal = TransientDownloadJournal(() async => dir);
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('notes the empty spots while the item is looked at, and drops the '
        'note once they are cleared', () async {
      present = {'before'};
      final release = await holdDownloads(
        [spot('before'), spot('new')],
        notes: journal,
        mediaId: 'm1',
      );

      final note = await journal.read();
      expect(note!.mediaId, 'm1');
      expect(note.keys, ['new']);

      present.add('new');
      await release();

      expect(removed, ['new']);
      expect(await journal.read(), isNull);
    });

    test('a download that cannot be removed keeps its note for the next '
        'start', () async {
      final release = await holdDownloads(
        [
          DownloadSpot(
            exists: () async => present.contains('held'),
            remove: () async => throw const FileSystemException('locked'),
            key: 'held',
          ),
        ],
        notes: journal,
        mediaId: 'm1',
      );
      present.add('held');

      await release();

      expect((await journal.read())!.keys, ['held']);
    });

    test('nothing empty, nothing noted', () async {
      present = {'a'};
      await holdDownloads([spot('a')], notes: journal, mediaId: 'm1');

      expect(await journal.read(), isNull);
    });

    test('at the next start, what a closed run left is removed and what '
        'was there before stays', () async {
      present = {'before'};
      await holdDownloads(
        [spot('before'), spot('new')],
        notes: journal,
        mediaId: 'm1',
      );
      // The app is closed mid-look: the release never runs.
      present.add('new');

      await clearLeftoverDownload(
        note: await journal.read(),
        mediaById: (id) async => MediaItem(
          id: id,
          mediaType: MediaType.photo,
          takenAt: DateTime.utc(2026),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        spotsOf: (_) async => [spot('before'), spot('new')],
      );

      expect(removed, ['new']);
      expect(present, {'before'});
    });

    test('a leftover whose item is gone removes nothing', () async {
      final cleared = await clearLeftoverDownload(
        note: (mediaId: 'gone', keys: const ['new']),
        mediaById: (_) async => null,
        spotsOf: (_) async => [spot('new')],
      );

      expect(removed, isEmpty);
      expect(cleared, isTrue);
    });

    test(
      'a leftover that cannot be removed says so, so its note stays',
      () async {
        present = {'held'};
        final cleared = await clearLeftoverDownload(
          note: (mediaId: 'm1', keys: const ['held']),
          mediaById: (id) async => MediaItem(
            id: id,
            mediaType: MediaType.photo,
            takenAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
          spotsOf: (_) async => [
            DownloadSpot(
              exists: () async => true,
              remove: () async => throw const FileSystemException('locked'),
              key: 'held',
            ),
          ],
        );

        expect(cleared, isFalse);
      },
    );

    test('takes away only what came while the item was looked at', () async {
      present = {'before'};
      final release = await holdDownloads([spot('before'), spot('new')]);

      present.add('new');
      await release();

      expect(removed, ['new']);
      expect(present, {'before'});
    });

    test('a spot still empty afterwards is left alone', () async {
      final release = await holdDownloads([spot('never')]);

      await release();

      expect(removed, isEmpty);
    });

    test('a spot that cannot be asked about is never removed', () async {
      final release = await holdDownloads([spot('x', failsToAsk: true)]);
      present.add('x');

      await release();

      expect(removed, isEmpty);
    });

    test('a failing removal is swallowed and the rest still go', () async {
      final release = await holdDownloads([
        DownloadSpot(
          exists: () async => present.contains('a'),
          remove: () async => throw const FileSystemException('locked'),
        ),
        spot('b'),
      ]);
      present.addAll({'a', 'b'});

      await release();

      expect(removed, ['b']);
    });
  });

  group('downloadSpotsOf', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('transient_downloads');
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    MediaItem item({
      MediaType type = MediaType.photo,
      MediaSourceType source = MediaSourceType.localFile,
      String? hash,
      String? url,
    }) => MediaItem(
      id: 'm',
      mediaType: type,
      sourceType: source,
      contentHash: hash,
      url: url,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    test(
      'a stored copy: its original and its rendition in the cache',
      () async {
        final asked = <(String, MediaCacheKind)>[];
        final gone = <(String, MediaCacheKind)>[];
        final spots = await downloadSpotsOf(
          item(hash: 'h1'),
          cached: (hash, kind) async {
            asked.add((hash, kind));
            return false;
          },
          removeCached: (hash, kind) async => gone.add((hash, kind)),
          networkVideoFile: (_) async => null,
        );

        expect(spots, hasLength(2));
        for (final s in spots) {
          await s.exists();
          await s.remove();
        }
        expect(asked, [
          ('h1', MediaCacheKind.original),
          ('h1', MediaCacheKind.rendition),
        ]);
        expect(gone, asked);
      },
    );

    test('a network video: its file in the video cache', () async {
      final file = File(p.join(dir.path, 'v.mp4'));
      final spots = await downloadSpotsOf(
        item(
          type: MediaType.video,
          source: MediaSourceType.manifestEntry,
          url: 'https://h.example/v.mp4',
        ),
        cached: (_, _) async => false,
        removeCached: (_, _) async {},
        networkVideoFile: (asked) async {
          expect(asked.url, 'https://h.example/v.mp4');
          return file;
        },
      );

      expect(spots, hasLength(1));
      expect(await spots.single.exists(), isFalse);
      await file.writeAsBytes([1]);
      expect(await spots.single.exists(), isTrue);
      await spots.single.remove();
      expect(await file.exists(), isFalse);
    });

    test(
      'a local photo with no stored copy has nothing to take away',
      () async {
        final spots = await downloadSpotsOf(
          item(),
          cached: (_, _) async => false,
          removeCached: (_, _) async {},
          networkVideoFile: (_) async => null,
        );

        expect(spots, isEmpty);
      },
    );
  });
}
