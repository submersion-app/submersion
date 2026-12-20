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

MediaItem _row(
  String id, {
  required String sub,
  required String code,
  int item = 1,
  String? dive = 'd1',
  bool missing = false,
  DateTime? created,
}) => MediaItem(
  id: id,
  diveId: dive,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.manifestEntry,
  url: _url(code, item),
  subscriptionId: sub,
  entryKey: 'k$item',
  isOrphaned: missing,
  takenAt: DateTime.utc(2024),
  createdAt: created ?? DateTime.utc(2024),
  updatedAt: DateTime.utc(2024),
);

ManifestEntry _entry(String code, int item) => ManifestEntry(
  entryKey: 'k$item',
  url: _url(code, item),
  mediaType: 'photo',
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
        (dive) async => dive == 'd1' ? 'me' : 'buddy',
      );
      expect(kept.map((r) => r.row.id), ['mine', 'loose']);
    });

    test('keeps every row without an active diver', () async {
      final rows = [
        (row: _row('x', sub: 'a', code: 'A'), owner: CrossAlbumOwner.live),
      ];
      expect(await sameDiverRows(rows, null, (_) async => 'other'), rows);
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
