import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Big-endian byte builders for hand-assembling ISO-BMFF (MP4/MOV/HEIC)
/// boxes in tests. A box is [size:uint32][type:4 ascii][payload].
List<int> u16(int v) => [(v >> 8) & 0xff, v & 0xff];

List<int> u32(int v) => [
  (v >> 24) & 0xff,
  (v >> 16) & 0xff,
  (v >> 8) & 0xff,
  v & 0xff,
];

List<int> u64(int v) => [...u32(v >> 32), ...u32(v & 0xffffffff)];

/// When [largeSize] is set the box uses the 64-bit form (size field == 1,
/// followed by an 8-byte size).
List<int> box(String type, List<int> payload, {bool largeSize = false}) {
  if (largeSize) {
    return [
      ...u32(1),
      ...type.codeUnits,
      ...u64(16 + payload.length),
      ...payload,
    ];
  }
  return [...u32(8 + payload.length), ...type.codeUnits, ...payload];
}

/// A FullBox: a box whose payload starts with 1 version byte + 3 flag bytes.
List<int> fullBox(String type, List<int> payload, {int version = 0}) =>
    box(type, [version, 0, 0, 0, ...payload]);

/// A 4x4 JPEG whose EXIF was populated by [configure] (dates, GPS, ...).
/// `encodeJpg` embeds whatever is on `image.exif`.
Uint8List jpegWithExif(void Function(img.ExifData exif) configure) {
  final image = img.Image(width: 4, height: 4);
  configure(image.exif);
  return img.encodeJpg(image);
}

/// A real TIFF/EXIF block lifted from an encoded JPEG's APP1 segment,
/// prefixed by the 4-byte tiff-header offset a HEIC `Exif` item carries.
List<int> exifItemPayload(void Function(img.ExifData) configure) {
  final jpg = jpegWithExif(configure);
  for (var i = 0; i + 3 < jpg.length; i++) {
    if (jpg[i] == 0xFF && jpg[i + 1] == 0xE1) {
      final segLen = (jpg[i + 2] << 8) | jpg[i + 3];
      return [...u32(6), ...jpg.sublist(i + 4, i + 2 + segLen)];
    }
  }
  throw StateError('no APP1 EXIF segment in encoded JPEG');
}

/// Minimal HEIC: ftyp, mdat holding the Exif payload, then meta whose iinf
/// declares an 'Exif' item and iloc points at the payload's absolute offset.
List<int> heicFile(void Function(img.ExifData) configure) {
  final ftyp = box('ftyp', 'heic'.codeUnits);
  final payload = exifItemPayload(configure);
  final mdat = box('mdat', payload);
  final payloadOffset = ftyp.length + 8;
  final infe = box('infe', [
    2, 0, 0, 0,
    ...u16(1), // item_ID
    ...u16(0), // protection_index
    ...'Exif'.codeUnits,
    0,
  ]);
  final iinf = box('iinf', [0, 0, 0, 0, ...u16(1), ...infe]);
  final iloc = box('iloc', [
    1, 0, 0, 0, // version 1 + flags
    0x44, // offset_size=4, length_size=4
    0x00, // base_offset_size=0, index_size=0
    ...u16(1), ...u16(1), // item_count, item_ID
    ...u16(0), // construction_method
    ...u16(0), // data_reference_index
    ...u16(1), // extent_count
    ...u32(payloadOffset),
    ...u32(payload.length),
  ]);
  final meta = box('meta', [0, 0, 0, 0, ...iinf, ...iloc]);
  return [...ftyp, ...mdat, ...meta];
}
