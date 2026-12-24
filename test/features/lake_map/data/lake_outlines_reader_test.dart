import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/data/lake_outlines_reader.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

Uint8List _outlines({int padTo = 0, String type = 'FeatureCollection'}) {
  final json = jsonEncode({
    'type': type,
    'features': [
      {
        'type': 'Feature',
        'id': 'ch-see',
        'properties': {'name': 'Sée'},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [9.0, 47.0],
              [9.1, 47.0],
              [9.1, 47.1],
              [9.0, 47.0],
            ],
          ],
        },
      },
    ],
  });
  // Trailing white space is valid JSON and makes the file as large as wanted.
  return utf8.encode(json.padRight(padTo));
}

LakePackAsset _assetOf(Uint8List bytes) => LakePackAsset(
  url: Uri.parse('https://example.org/outlines.geojson'),
  size: bytes.length,
  sha256: sha256.convert(bytes).toString(),
);

void main() {
  for (final (size, padTo) in [
    ('small', 0),
    ('large', kLakeOutlinesInlineMaxBytes + 1),
  ]) {
    test('reads a $size outlines file', () async {
      final bytes = _outlines(padTo: padTo);
      final outlines = await readLakeOutlines(bytes, _assetOf(bytes));
      expect(outlines!.single.waterId, 'ch-see');
      expect(outlines.single.name, 'Sée');
      expect(outlines.single.polygons.single.outer, hasLength(4));
    });

    test('a $size file of another size or checksum is null', () async {
      final bytes = _outlines(padTo: padTo);
      final asset = _assetOf(bytes);
      expect(
        await readLakeOutlines(bytes, asset.copyWith(size: bytes.length + 1)),
        isNull,
      );
      expect(
        await readLakeOutlines(bytes, asset.copyWith(sha256: 'a' * 64)),
        isNull,
      );
    });

    test('a $size file that is no outlines file says why', () async {
      final bytes = _outlines(padTo: padTo, type: 'Feature');
      await expectLater(
        readLakeOutlines(bytes, _assetOf(bytes)),
        throwsA(isA<LakeOutlineException>()),
      );
    });
  }

  test('a large file is read off the UI isolate', () async {
    final bytes = _outlines(padTo: kLakeOutlinesInlineMaxBytes + 1);
    var turns = 0;
    Timer.run(() => turns++);
    await readLakeOutlines(bytes, _assetOf(bytes));
    // Read here, it would finish before the event loop got a turn.
    expect(turns, 1);
  });
}
