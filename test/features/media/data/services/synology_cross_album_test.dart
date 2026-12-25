import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

SynologyShareLink _album(String code, {String host = 'nas.example.com'}) =>
    SynologyShareLink.tryParseShareUrl('https://$host/mo/sharing/$code')!;

String _url(String code, int item, {String host = 'nas.example.com'}) => _album(
  code,
  host: host,
).originalUri(id: item, cacheKey: '${item}_1').toString();

String _previewUrl(String code, int item) => _album(code)
    .thumbnailUri(
      id: item,
      cacheKey: '${item}_1',
      size: SynologyThumbnailSize.xl,
    )
    .toString();

MediaItem _row(
  String id, {
  required String sub,
  required String code,
  int item = 1,
  String? dive = 'd1',
  bool missing = false,
  DateTime? created,
  bool preview = false,
  String? filename,
  String? key,
}) => MediaItem(
  id: id,
  diveId: dive,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.manifestEntry,
  url: preview ? _previewUrl(code, item) : _url(code, item),
  originalFilename: filename,
  subscriptionId: sub,
  entryKey: key ?? 'k$item',
  isOrphaned: missing,
  takenAt: DateTime.utc(2024),
  createdAt: created ?? DateTime.utc(2024),
  updatedAt: DateTime.utc(2024),
);

ManifestEntry _entry(
  String code,
  int item, {
  String? filename,
  bool preview = false,
  String? key,
}) => ManifestEntry(
  entryKey: key ?? 'k$item',
  url: preview ? _previewUrl(code, item) : _url(code, item),
  mediaType: 'photo',
  filename: filename,
);

/// The cross-album rules of issue #5983.
void main() {
  group('synologyNasItemIdentity', () {
    test('is the same for one photo in two albums of a NAS', () {
      expect(
        synologyNasItemIdentity(_url('A', 7)),
        synologyNasItemIdentity(_url('B', 7)),
      );
    });

    test('differs for another NAS and another photo', () {
      expect(
        synologyNasItemIdentity(_url('A', 7)),
        isNot(synologyNasItemIdentity(_url('A', 7, host: 'other.example'))),
      );
      expect(
        synologyNasItemIdentity(_url('A', 7)),
        isNot(synologyNasItemIdentity(_url('A', 8))),
      );
    });

    test('is the same for links with and without the /photo prefix', () {
      final prefixed = SynologyShareLink.tryParseShareUrl(
        'https://nas.example.com/photo/mo/sharing/B',
      )!.originalUri(id: 7, cacheKey: '7_1').toString();
      expect(
        synologyNasItemIdentity(prefixed),
        synologyNasItemIdentity(_url('A', 7)),
      );
    });

    test('is null for any other URL', () {
      expect(synologyNasItemIdentity('https://example.com/a.jpg'), isNull);
      expect(synologyNasItemIdentity('not a url %%'), isNull);
    });
  });

  group('planSynologyCrossAlbum', () {
    test('an active row of a live album holds the photo', () {
      final plan = planSynologyCrossAlbum(
        [_entry('B', 1)],
        [(row: _row('r', sub: 'a', code: 'A'), owner: CrossAlbumOwner.live)],
      );
      expect(plan.heldElsewhere, hasLength(1));
      expect(plan.fresh, isEmpty);
      expect(plan.takeOver, isEmpty);
    });

    test('a missing row is taken over, the oldest first', () {
      final plan = planSynologyCrossAlbum(
        [_entry('B', 1)],
        [
          (
            row: _row(
              'newer',
              sub: 'a',
              code: 'A',
              missing: true,
              created: DateTime.utc(2025),
            ),
            owner: CrossAlbumOwner.live,
          ),
          (
            row: _row('older', sub: 'c', code: 'C', missing: true),
            owner: CrossAlbumOwner.gone,
          ),
        ],
      );
      expect(plan.takeOver.keys, ['older']);
    });

    test('a row of an album not received yet keeps the photo for it', () {
      final plan = planSynologyCrossAlbum(
        [_entry('B', 1)],
        [
          (
            row: _row('r', sub: 'x', code: 'A', missing: true),
            owner: CrossAlbumOwner.unknown,
          ),
        ],
      );
      expect(plan.heldElsewhere, hasLength(1));
    });

    test('an entry no row knows is fresh', () {
      final plan = planSynologyCrossAlbum(
        [_entry('B', 2)],
        [(row: _row('r', sub: 'a', code: 'A'), owner: CrossAlbumOwner.live)],
      );
      expect(plan.fresh, hasLength(1));
    });
  });

  group('planSynologyCrossAlbum, which row stands for a photo', () {
    CrossAlbumPlan plan(
      MediaItem row,
      CrossAlbumOwner owner, {
      ManifestEntry? entry,
      bool takesOver = true,
    }) => planSynologyCrossAlbum(
      [entry ?? _entry('B', 1)],
      [(row: row, owner: owner)],
      takesOver: takesOver,
    );

    test('an album that cannot be read here gives its photo up', () {
      final p = plan(
        _row('r', sub: 'a', code: 'A'),
        CrossAlbumOwner.unreadable,
      );
      expect(p.takeOver.keys, ['r']);
    });

    test('a reused item id with another file name is another photo', () {
      for (final owner in [CrossAlbumOwner.live, CrossAlbumOwner.gone]) {
        final p = plan(
          _row('r', sub: 'a', code: 'A', filename: 'frogfish.jpg'),
          owner,
          entry: _entry('B', 1, filename: 'wreck.jpg'),
        );
        expect(p.fresh, hasLength(1), reason: '$owner');
      }
    });

    test('a renamed photo is the same photo while its capture time and size '
        'are, with or without the id a shared key carries', () {
      for (final key in ['t100-s5', 't100-s5-i1']) {
        final p = plan(
          _row('r', sub: 'a', code: 'A', filename: 'IMG_1.jpg', key: key),
          CrossAlbumOwner.live,
          entry: _entry('B', 1, filename: 'frogfish.jpg', key: 't100-s5'),
        );
        expect(p.heldElsewhere, hasLength(1), reason: key);
      }
      final other = plan(
        _row('r', sub: 'a', code: 'A', filename: 'IMG_1.jpg', key: 't100-s5'),
        CrossAlbumOwner.live,
        entry: _entry('B', 1, filename: 'frogfish.jpg', key: 't100-s6'),
      );
      expect(other.fresh, hasLength(1));
    });

    test('the original replaces a preview, never the other way round', () {
      final preview = _row('r', sub: 'a', code: 'A', preview: true);
      expect(plan(preview, CrossAlbumOwner.live).takeOver.keys, ['r']);
      expect(
        plan(
          _row('r', sub: 'a', code: 'A'),
          CrossAlbumOwner.live,
          entry: _entry('B', 1, preview: true),
        ).heldElsewhere,
        hasLength(1),
      );
    });

    test('a one-off import takes nothing over and drops nothing', () {
      final row = _row('r', sub: 'a', code: 'A');
      CrossAlbumPlan oneOff(CrossAlbumOwner o) =>
          plan(row, o, takesOver: false);
      expect(oneOff(CrossAlbumOwner.gone).fresh, hasLength(1));
      expect(oneOff(CrossAlbumOwner.gone).takeOver, isEmpty);
      expect(oneOff(CrossAlbumOwner.unreadable).fresh, hasLength(1));
      expect(oneOff(CrossAlbumOwner.paused).heldElsewhere, hasLength(1));
      expect(oneOff(CrossAlbumOwner.live).heldElsewhere, hasLength(1));
    });
  });

  group('planSynologyRestores', () {
    final lost = _row('ann', sub: 'a', code: 'A', missing: true);

    test('lends a row its URL where the album shows the photo on another '
        'dive', () {
      final p = planSynologyRestores(
        entries: [_entry('B', 1)],
        own: [_row('ben', sub: 'b', code: 'B', dive: 'd2')],
        others: [(row: lost, owner: CrossAlbumOwner.live)],
        activeCodes: {'A', 'B'},
      );
      expect(p.lend.map((l) => l.row.id), ['ann']);
      expect(p.takeOver, isEmpty);
    });

    test('takes a row over where the album has none for the photo', () {
      final p = planSynologyRestores(
        entries: [_entry('B', 1)],
        own: const [],
        others: [(row: lost, owner: CrossAlbumOwner.live)],
        activeCodes: {'A', 'B'},
      );
      expect(p.takeOver.keys, ['ann']);
    });

    test('never puts a photo on a dive twice, nor touches a row that is '
        'fine or not received yet', () {
      final p = planSynologyRestores(
        entries: [_entry('B', 1)],
        own: [_row('own', sub: 'b', code: 'B')],
        others: [
          (row: lost, owner: CrossAlbumOwner.live),
          (
            row: _row('fine', sub: 'c', code: 'C', dive: 'd3'),
            owner: CrossAlbumOwner.live,
          ),
          (
            row: _row('new', sub: 'x', code: 'X', dive: 'd4', missing: true),
            owner: CrossAlbumOwner.unknown,
          ),
        ],
        activeCodes: {'A', 'B', 'C'},
      );
      expect(p.lend, isEmpty);
      expect(p.takeOver, isEmpty);
    });
  });

  group('sameDiverRows', () {
    test('leaves out rows on another diver\'s dive', () async {
      final rows = [
        (row: _row('mine', sub: 'a', code: 'A'), owner: CrossAlbumOwner.live),
        (
          row: _row('buddy', sub: 'b', code: 'B', dive: 'd2'),
          owner: CrossAlbumOwner.live,
        ),
        (
          row: _row('loose', sub: 'c', code: 'C', dive: null),
          owner: CrossAlbumOwner.live,
        ),
      ];
      final kept = await sameDiverRows(
        rows,
        'me',
        (dives) async => {for (final d in dives) d: d == 'd1' ? 'me' : 'buddy'},
      );
      expect(kept.map((r) => r.row.id), ['mine', 'loose']);
    });

    test('keeps every row without an active diver', () async {
      final rows = [
        (row: _row('x', sub: 'a', code: 'A'), owner: CrossAlbumOwner.live),
      ];
      expect(await sameDiverRows(rows, null, (_) async => const {}), rows);
    });
  });

  group('findSynologyCrossAlbumCopies', () {
    test('pairs copies on the same dive with the oldest active row', () {
      final pairs = findSynologyCrossAlbumCopies([
        _row('copy', sub: 'b', code: 'B', created: DateTime.utc(2025)),
        _row('keep', sub: 'a', code: 'A'),
      ]);
      expect(pairs.single.missing.id, 'copy');
      expect(pairs.single.twin.id, 'keep');
    });

    test('the oldest row stays the keeper but takes the place of the copy '
        'this device can read', () {
      final pairs = findSynologyCrossAlbumCopies(
        [
          _row('keep', sub: 'a', code: 'A'),
          _row('copy', sub: 'b', code: 'B', created: DateTime.utc(2025)),
        ],
        readable: {'B'},
      );
      expect(pairs.single.twin.id, 'keep');
      expect(pairs.single.missing.id, 'copy');
      expect(pairs.single.keeperMoves, isTrue);
    });

    test('copies no readable album holds stay as they are', () {
      final pairs = findSynologyCrossAlbumCopies(
        [_row('keep', sub: 'a', code: 'A'), _row('copy', sub: 'b', code: 'B')],
        readable: {'C'},
      );
      expect(pairs, isEmpty);
    });

    test('a row is as readable as the album its photo is shown through', () {
      final pairs = findSynologyCrossAlbumCopies(
        [
          _row('keep', sub: 'a', code: 'B'),
          _row('copy', sub: 'c', code: 'C', created: DateTime.utc(2025)),
        ],
        readable: {'A', 'C'},
      );
      expect(pairs.single.twin.id, 'keep');
      expect(pairs.single.keeperMoves, isTrue);
    });

    test('the keeper takes the place of the copy with the original', () {
      final pairs = findSynologyCrossAlbumCopies([
        _row('keep', sub: 'a', code: 'A', preview: true),
        _row('copy', sub: 'b', code: 'B', created: DateTime.utc(2025)),
      ]);
      expect(pairs.single.keeperMoves, isTrue);
    });

    test('pairs copies imported before and after a rename', () {
      final before = _row(
        'r1',
        sub: 'a',
        code: 'A',
        filename: 'IMG_1.jpg',
        key: 't100-s5',
      );
      final after = _row(
        'r2',
        sub: 'b',
        code: 'B',
        filename: 'frogfish.jpg',
        key: 't100-s5',
        created: DateTime.utc(2025),
      );
      expect(findSynologyCrossAlbumCopies([before, after]), hasLength(1));
      expect(stillSynologyCrossAlbumCopy(after, before), isTrue);

      final other = after.copyWith(entryKey: 't100-s6');
      expect(findSynologyCrossAlbumCopies([before, other]), isEmpty);
      expect(stillSynologyCrossAlbumCopy(other, before), isFalse);
    });

    test('leaves copies on different dives apart', () {
      final pairs = findSynologyCrossAlbumCopies([
        _row('mine', sub: 'a', code: 'A'),
        _row('buddy', sub: 'b', code: 'B', dive: 'd2'),
      ]);
      expect(pairs, isEmpty);
    });

    test('leaves a group without an active row alone', () {
      final pairs = findSynologyCrossAlbumCopies([
        _row('x', sub: 'a', code: 'A', missing: true),
        _row('y', sub: 'b', code: 'B', missing: true),
      ]);
      expect(pairs, isEmpty);
    });

    test('two rows of one album are no cross-album copies', () {
      final pairs = findSynologyCrossAlbumCopies([
        _row('x', sub: 'a', code: 'A'),
        _row('y', sub: 'a', code: 'A2'),
      ]);
      expect(pairs, isEmpty);
    });
  });
}
