import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merge.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

final _link = SynologyShareLink.tryParseShareUrl(
  'https://nas.example.com/mo/sharing/code1',
)!;

String _original(int id, String cacheKey) =>
    _link.originalUri(id: id, cacheKey: cacheKey).toString();

MediaItem _row(
  String id,
  String url, {
  bool missing = false,
  String? filename,
  int? width,
  int? height,
}) => MediaItem(
  id: id,
  originalFilename: filename,
  width: width,
  height: height,
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2024, 6, 1, 12),
  sourceType: MediaSourceType.manifestEntry,
  url: url,
  entryKey: 'k-$id',
  isOrphaned: missing,
  createdAt: DateTime.utc(2024),
  updatedAt: DateTime.utc(2024),
);

/// Rows an earlier poll duplicated, found again (issue #5404).
void main() {
  test('rows of one item whose file name or pixel size disagree are no '
      'pair, as the re-keying leaves them', () {
    expect(
      findManifestDuplicates([
        _row('old', _original(42, '42_1'), missing: true, filename: 'a.jpg'),
        _row('new', _original(42, '42_2'), filename: 'b.jpg'),
      ]),
      isEmpty,
    );
    expect(
      findManifestDuplicates([
        _row(
          'old',
          _original(42, '42_1'),
          missing: true,
          width: 4000,
          height: 3000,
        ),
        _row('new', _original(42, '42_2'), width: 4000, height: 2000),
      ]),
      isEmpty,
    );
  });

  test('a turned photo, a name in other case, or what one row does not '
      'know still pair', () {
    final pairs = findManifestDuplicates([
      _row(
        'old',
        _original(42, '42_1'),
        missing: true,
        filename: 'IMG_1.JPG',
        width: 4000,
        height: 3000,
      ),
      _row(
        'new',
        _original(42, '42_2'),
        filename: 'img_1.jpg',
        width: 3000,
        height: 4000,
      ),
      _row('o2', _original(43, '43_1'), missing: true, filename: 'c.jpg'),
      _row('n2', _original(43, '43_2')),
    ]);
    expect(
      [for (final p in pairs) (p.missing.id, p.twin.id)],
      [('old', 'new'), ('o2', 'n2')],
    );
  });

  test('a missing row and the one active row of the same item pair up', () {
    final pairs = findManifestDuplicates([
      _row('old', _original(42, '42_1'), missing: true),
      _row('new', _original(42, '42_2')),
      _row('other', _original(43, '43_1')),
    ]);

    expect(
      [for (final p in pairs) (p.missing.id, p.twin.id)],
      [('old', 'new')],
    );
  });

  test('only one to one: two active rows of an item pair with none', () {
    final pairs = findManifestDuplicates([
      _row('old', _original(42, '42_1'), missing: true),
      _row('a', _original(42, '42_2')),
      _row('b', _original(42, '42_3')),
    ]);
    expect(pairs, isEmpty);
  });

  test('only one to one: two missing rows of an item pair with none', () {
    final pairs = findManifestDuplicates([
      _row('old1', _original(42, '42_1'), missing: true),
      _row('old2', _original(42, '42_0'), missing: true),
      _row('new', _original(42, '42_2')),
    ]);
    expect(pairs, isEmpty);
  });

  test('a missing row with no active twin stays as it is', () {
    expect(
      findManifestDuplicates([
        _row('old', _original(42, '42_1'), missing: true),
      ]),
      isEmpty,
    );
  });

  test('rows with no item id are never paired', () {
    final pairs = findManifestDuplicates([
      _row('old', 'https://example.com/a.jpg', missing: true),
      _row('new', 'https://example.com/a.jpg'),
    ]);
    expect(pairs, isEmpty);
  });
}
