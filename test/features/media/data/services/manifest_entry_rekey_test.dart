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

    test('the same item id in another share is a different item', () {
      final other = SynologyShareLink.tryParseShareUrl(
        'https://nas.example.com/mo/sharing/code2',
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

    test('any other feed names an item by its URL', () {
      expect(
        manifestItemIdentity('https://feed.example.com/a.jpg'),
        manifestItemIdentity('https://feed.example.com/a.jpg'),
      );
      expect(
        manifestItemIdentity('https://feed.example.com/a.jpg'),
        isNot(manifestItemIdentity('https://feed.example.com/b.jpg')),
      );
    });

    test('a URL spelled two ways is one item', () {
      expect(
        manifestItemIdentity('HTTPS://Feed.Example.com/a.jpg'),
        manifestItemIdentity('https://feed.example.com/a.jpg'),
      );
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

    test('a feed entry keyed on URL and time keeps its row', () {
      // JSON/CSV/Atom without an id fall back to a hash of URL and time.
      const url = 'https://feed.example.com/a.jpg';
      final plan = planManifestRekeys(
        stale: [_row('r1', 'hash-old', url)],
        fresh: [_entry('hash-new', url)],
      );
      expect(plan.rekeyed.single.row.id, 'r1');
      expect(plan.remaining, isEmpty);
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

    test('a reused URL showing another file is not the same item', () {
      // A numbered file name that wrapped around: same URL, other photo.
      const url = 'https://feed.example.com/1.jpg';
      final row = _row(
        'r1',
        'hash-old',
        url,
      ).copyWith(originalFilename: 'IMG_0001.JPG');
      const entry = ManifestEntry(
        entryKey: 'hash-new',
        url: url,
        filename: 'IMG_9001.JPG',
      );
      final plan = planManifestRekeys(stale: [row], fresh: [entry]);
      expect(plan.rekeyed, isEmpty);
      expect(plan.remaining, [entry]);
    });

    test('the file name is compared without case', () {
      const url = 'https://feed.example.com/1.jpg';
      final row = _row('r1', 'k1', url).copyWith(originalFilename: 'a.jpg');
      const entry = ManifestEntry(entryKey: 'k2', url: url, filename: 'A.JPG');
      expect(
        planManifestRekeys(stale: [row], fresh: [entry]).rekeyed,
        hasLength(1),
      );
    });

    test('another pixel size is not the same item, a turned one is', () {
      const url = 'https://feed.example.com/1.jpg';
      final row = _row('r1', 'k1', url).copyWith(width: 4000, height: 3000);
      ManifestEntry sized(int w, int h) =>
          ManifestEntry(entryKey: 'k2', url: url, width: w, height: h);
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
}
