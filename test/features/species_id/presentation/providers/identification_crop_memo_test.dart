import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/presentation/providers/identification_crop_memo.dart';

/// The crops drawn lately, so a tile scrolling back paints at once rather
/// than reading and decoding its crop again (issue #5996).
void main() {
  Uint8List bytes(int seed) => Uint8List.fromList([seed, seed + 1, seed + 2]);

  test('nothing is remembered before a crop is drawn', () {
    expect(IdentificationCropMemo().remembered(('m1', 'i1')), isNull);
  });

  test('a crop read again with the same bytes keeps its image provider, so '
      'the decoded picture is found in the image cache', () {
    final memo = IdentificationCropMemo();
    final first = memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    final again = memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    expect(identical(first, again), isTrue);
    expect(memo.remembered(('m1', 'i1')), same(first));
  });

  test('a crop written anew gets a new image provider', () {
    final memo = IdentificationCropMemo();
    final first = memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    final changed = memo.providerFor(('m1', 'i1'), CropBytes(bytes(9)));
    expect(changed, isNot(same(first)));
    expect(memo.remembered(('m1', 'i1')), same(changed));
  });

  test('a crop kept as a file is drawn from that file', () {
    final memo = IdentificationCropMemo();
    final file = File(p.join(Directory.systemTemp.path, 'crop.jpg'));
    final provider = memo.providerFor(('m1', 'i1'), CropFile(file));
    expect(provider, isA<FileImage>());
    expect((provider as FileImage).file.path, file.path);
    expect(
      memo.providerFor(('m1', 'i1'), CropFile(file)),
      same(provider),
    );
  });

  test('the crop drawn longest ago is forgotten past the limit', () {
    final memo = IdentificationCropMemo(maxItems: 2);
    memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    memo.providerFor(('m2', 'i2'), CropBytes(bytes(2)));
    // Drawn again: now the one seen last.
    memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    memo.providerFor(('m3', 'i3'), CropBytes(bytes(3)));

    expect(memo.remembered(('m1', 'i1')), isNotNull);
    expect(memo.remembered(('m2', 'i2')), isNull);
    expect(memo.remembered(('m3', 'i3')), isNotNull);
  });

  test('a crop no longer there is forgotten', () {
    final memo = IdentificationCropMemo();
    memo.providerFor(('m1', 'i1'), CropBytes(bytes(1)));
    memo.forget(('m1', 'i1'));
    expect(memo.remembered(('m1', 'i1')), isNull);
  });
}
