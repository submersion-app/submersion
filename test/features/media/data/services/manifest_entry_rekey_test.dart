import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/services/manifest_entry_rekey.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

final _link = SynologyShareLink.tryParseShareUrl(
  'https://nas.example.com/mo/sharing/code1',
)!;

String _original(int id, String cacheKey) =>
    _link.originalUri(id: id, cacheKey: cacheKey).toString();

/// [_original] with the URL another album of the same NAS gives the item.
String _throughOtherAlbum(int id, String cacheKey) =>
    SynologyShareLink.tryParseShareUrl(
      'https://nas.example.com/mo/sharing/code2',
    )!.originalUri(id: id, cacheKey: cacheKey).toString();

MediaItem _row(String id, String key, String url) => MediaItem(
  id: id,
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2024, 6, 1, 12),
  sourceType: MediaSourceType.manifestEntry,
  url: url,
  entryKey: key,
  createdAt: DateTime.utc(2024),
  updatedAt: DateTime.utc(2024),
);

ManifestEntry _entry(String key, String url) =>
    ManifestEntry(entryKey: key, url: url);

void main() {
  group('manifestItemIdentity', () {
    test('a Synology item is named by its share and item id', () {
      // A corrected capture time rewrites the file: the cache key moves,
      // the item id stays.
      expect(
        manifestItemIdentity(_original(42, '42_1700000000')),
        manifestItemIdentity(_original(42, '42_1700003600')),
      );
    });

    test('every rendition of one Synology item is the same item', () {
      final thumb = _link
          .thumbnailUri(
            id: 42,
            cacheKey: '42_1',
            size: SynologyThumbnailSize.xl,
          )
          .toString();
      final stream = _link.streamUri(id: 42, cacheKey: '42_2').toString();
      expect(manifestItemIdentity(thumb), manifestItemIdentity(stream));
    });

    test('two Synology items are different items', () {
      expect(
        manifestItemIdentity(_original(42, '42_1')),
        isNot(manifestItemIdentity(_original(43, '43_1'))),
      );
    });

    test('one item is the same item through another share of its NAS', () {
      // A row can show its photo through another album's URL (#5983).
      expect(
        manifestItemIdentity(_original(42, '42_1')),
        manifestItemIdentity(_throughOtherAlbum(42, '42_1')),
      );
    });

    test('the same item id on another NAS is a different item', () {
      final other = SynologyShareLink.tryParseShareUrl(
        'https://other.example.org/mo/sharing/code1',
      )!;
      expect(
        manifestItemIdentity(_original(42, '42_1')),
        isNot(
          manifestItemIdentity(
            other.originalUri(id: 42, cacheKey: '42_1').toString(),
          ),
        ),
      );
    });

    test('any other feed URL names no item', () {
      // A reused URL can carry another photo; nothing in such a feed tells
      // that apart from a corrected time.
      expect(manifestItemIdentity('https://feed.example.com/a.jpg'), isNull);
      expect(manifestItemIdentity('not a url %%'), isNull);
    });
  });

  group('planManifestRekeys', () {
    test('a stale row takes the new key of the same Synology item', () {
      final row = _row('r1', 't100-s5', _original(42, '42_100'));
      final entry = _entry('t3700-s6', _original(42, '42_3700'));

      final plan = planManifestRekeys(stale: [row], fresh: [entry]);

      expect(plan.rekeyed, hasLength(1));
      expect(plan.rekeyed.single.row.id, 'r1');
      expect(plan.rekeyed.single.entry, entry);
      expect(plan.remaining, isEmpty);
    });

    test('a feed entry at the same URL under a new key is not taken', () {
      // JSON/CSV without an id key an entry on a hash of URL and time: the
      // same URL may now be another photo.
      const url = 'https://feed.example.com/a.jpg';
      final entry = _entry('hash-new', url);
      final plan = planManifestRekeys(
        stale: [_row('r1', 'hash-old', url)],
        fresh: [entry],
      );
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('an entry of a different item is left for the import', () {
      final entry = _entry('k2', _original(43, '43_1'));
      final plan = planManifestRekeys(
        stale: [_row('r1', 'k1', _original(42, '42_1'))],
        fresh: [entry],
      );
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('two stale rows of one item take over nothing', () {
      final entry = _entry('k3', _original(42, '42_3'));
      final plan = planManifestRekeys(
        stale: [
          _row('r1', 'k1', _original(42, '42_1')),
          _row('r2', 'k2', _original(42, '42_2')),
        ],
        fresh: [entry],
      );
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('two entries of one item take over nothing', () {
      final a = _entry('k2', _original(42, '42_2'));
      final b = _entry('k3', _original(42, '42_3'));
      final plan = planManifestRekeys(
        stale: [_row('r1', 'k1', _original(42, '42_1'))],
        fresh: [a, b],
      );
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [a, b]);
    });

    test('a stale row without a URL is never matched', () {
      final entry = _entry('k2', 'https://feed.example.com/a.jpg');
      final row = _row('r1', 'k1', 'x').copyWith(url: null);
      final plan = planManifestRekeys(stale: [row], fresh: [entry]);
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('another file name under the same item id is not the same item', () {
      final row = _row(
        'r1',
        'k1',
        _original(42, '42_1'),
      ).copyWith(originalFilename: 'IMG_0001.JPG');
      final entry = ManifestEntry(
        entryKey: 'k2',
        url: _original(42, '42_2'),
        filename: 'IMG_9001.JPG',
      );
      final plan = planManifestRekeys(stale: [row], fresh: [entry]);
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('the file name is compared without case', () {
      final row = _row(
        'r1',
        'k1',
        _original(42, '42_1'),
      ).copyWith(originalFilename: 'a.jpg');
      final entry = ManifestEntry(
        entryKey: 'k2',
        url: _original(42, '42_2'),
        filename: 'A.JPG',
      );
      expect(
        planManifestRekeys(stale: [row], fresh: [entry]).rekeyed,
        hasLength(1),
      );
    });

    test('another pixel size is not the same item, a turned one is', () {
      final row = _row(
        'r1',
        'k1',
        _original(42, '42_1'),
      ).copyWith(width: 4000, height: 3000);
      ManifestEntry sized(int w, int h) => ManifestEntry(
        entryKey: 'k2',
        url: _original(42, '42_2'),
        width: w,
        height: h,
      );
      expect(
        planManifestRekeys(stale: [row], fresh: [sized(1920, 1080)]).rekeyed,
        isEmpty,
      );
      expect(
        planManifestRekeys(stale: [row], fresh: [sized(3000, 4000)]).rekeyed,
        hasLength(1),
      );
    });

    test('nothing stale, nothing to do', () {
      final entry = _entry('k1', 'https://feed.example.com/a.jpg');
      final plan = planManifestRekeys(stale: const [], fresh: [entry]);
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });
  });

  group('keyPassedToAnotherItem', () {
    // Synology appends an item's id to a key two items share, the lowest id
    // keeping the plain key, so a key can pass from one item to another when
    // a corrected time joins a group.
    final listed = listedManifestItems([
      _entry('t200-s6', _original(42, '42_2')),
      _entry('t200-s6-i43', _original(43, '43_1')),
    ]);

    test('a key now held by another item the feed still lists', () {
      expect(
        keyPassedToAnotherItem(
          _row('r43', 't200-s6', _original(43, '43_1')),
          _entry('t200-s6', _original(42, '42_2')),
          listed,
        ),
        isTrue,
      );
    });

    test('a key passed on while the row shows its item through another '
        'album', () {
      expect(
        keyPassedToAnotherItem(
          _row('r43', 't200-s6', _throughOtherAlbum(43, '43_1')),
          _entry('t200-s6', _original(42, '42_2')),
          listed,
        ),
        isTrue,
      );
    });

    test('the same item under its key', () {
      expect(
        keyPassedToAnotherItem(
          _row('r42', 't200-s6', _original(42, '42_1')),
          _entry('t200-s6', _original(42, '42_2')),
          listed,
        ),
        isFalse,
      );
    });

    test('an item re-indexed under a new id keeps its row', () {
      // A move through File Station gives the item a new id; the old id is
      // listed nowhere, so the key still stands for the row.
      expect(
        keyPassedToAnotherItem(
          _row('r7', 't200-s6', _original(7, '7_1')),
          _entry('t200-s6', _original(42, '42_2')),
          listed,
        ),
        isFalse,
      );
    });

    test('a feed without item ids is matched on the key alone', () {
      const url = 'https://feed.example.com/a.jpg';
      expect(
        keyPassedToAnotherItem(
          _row('r1', 'photo-a', url),
          _entry('photo-a', 'https://feed.example.com/b.jpg'),
          listedManifestItems([_entry('photo-a', url)]),
        ),
        isFalse,
      );
    });
  });
}
