import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';

/// Bytes in memory, counting the reads.
class _MemorySource implements RangeSource {
  _MemorySource(this.bytes);

  final Uint8List bytes;
  int reads = 0;

  @override
  Future<Uint8List> read(int offset, int length) async {
    reads++;
    final end = (offset + length).clamp(0, bytes.length);
    return Uint8List.sublistView(bytes, offset.clamp(0, bytes.length), end);
  }

  @override
  Future<void> close() async {}
}

Uint8List _fixture(String name) =>
    File(p.join('test', 'fixtures', 'lake_map', name)).readAsBytesSync();

String _text(Uint8List? bytes) => String.fromCharCodes(bytes!);

void main() {
  group('tileId', () {
    // Reference values from the pmtiles Python package (zxy_to_tileid).
    for (final (z, x, y, id) in [
      (0, 0, 0, 0),
      (1, 0, 0, 1),
      (1, 1, 0, 4),
      (1, 1, 1, 3),
      (1, 0, 1, 2),
      (3, 5, 2, 76),
      (7, 100, 37, 18398),
      (12, 2131, 1432, 19843130),
      (17, 68000, 45000, 20326746517),
    ]) {
      test('$z/$x/$y', () => expect(tileId(z, x, y), id));
    }

    test('out of range', () {
      expect(() => tileId(2, 4, 0), throwsRangeError);
      expect(() => tileId(-1, 0, 0), throwsRangeError);
    });
  });

  group('PmTilesReader', () {
    test('reads the header and every tile of a small archive', () async {
      final reader = await PmTilesReader.open(
        _MemorySource(_fixture('tiny.pmtiles')),
      );
      expect(reader.header.minZoom, 0);
      expect(reader.header.maxZoom, 2);
      expect(reader.header.tileType, 4); // WebP
      expect(reader.header.minLon, closeTo(9.0, 1e-6));
      expect(reader.header.maxLat, closeTo(47.2, 1e-6));
      for (var z = 0; z <= 2; z++) {
        for (var x = 0; x < 1 << z; x++) {
          for (var y = 0; y < 1 << z; y++) {
            expect(_text(await reader.tile(z, x, y)), 'tile $z/$x/$y');
          }
        }
      }
    });

    test('a tile the archive does not have is null', () async {
      final reader = await PmTilesReader.open(
        _MemorySource(_fixture('tiny.pmtiles')),
      );
      expect(await reader.tile(3, 0, 0), isNull);
    });

    test('follows leaf directories (gzip) and caches them', () async {
      final source = _MemorySource(_withLeaves());
      final reader = await PmTilesReader.open(source);
      expect(_text(await reader.tile(0, 0, 0)), 'tile 0');
      expect(_text(await reader.tile(2, 1, 1)), 'tile ${tileId(2, 1, 1)}');
      expect(_text(await reader.tile(3, 0, 0)), 'tile ${tileId(3, 0, 0)}');
      expect(await reader.tile(4, 0, 0), isNull); // past the last run
      final reads = source.reads;
      // A tile in a cached leaf costs one read, the tile's own.
      expect(_text(await reader.tile(2, 0, 0)), 'tile ${tileId(2, 0, 0)}');
      expect(source.reads, reads + 1);
    });

    test('a short tile read is damage, not a tile', () async {
      final source = _ShortSource(_withLeaves());
      final reader = await PmTilesReader.open(source);
      source.cutFrom = reader.header.tileDataOffset;
      await expectLater(reader.tile(0, 0, 0), throwsA(isA<PmTilesException>()));
    });

    test('a damaged gzip directory is damage to the archive', () async {
      final bytes = _withLeaves();
      final leafOffset = ByteData.sublistView(
        bytes,
      ).getUint64(40, Endian.little);
      // The first leaf no longer starts with the gzip signature.
      bytes[leafOffset] = 0;
      bytes[leafOffset + 1] = 0;
      final reader = await PmTilesReader.open(_MemorySource(bytes));
      await expectLater(reader.tile(1, 0, 0), throwsA(isA<PmTilesException>()));
    });

    test('a directory count beyond its bytes is refused unread', () async {
      // Root directory: a count of 2^35 entries in five bytes, then three.
      await expectLater(
        PmTilesReader.open(
          _MemorySource(
            _withRoot([0x80, 0x80, 0x80, 0x80, 0x80, 0x01, 0, 0, 0]),
          ),
        ),
        throwsA(isA<PmTilesException>()),
      );
    });

    test('something else is rejected', () async {
      expect(
        PmTilesReader.open(
          _MemorySource(Uint8List.fromList(List.filled(200, 7))),
        ),
        throwsA(isA<PmTilesException>()),
      );
    });
  });
}

/// Like [_MemorySource], but a read at or past [cutFrom] comes back one byte
/// short, as from a server that ends the answer early.
class _ShortSource extends _MemorySource {
  _ShortSource(super.bytes);

  int? cutFrom;

  @override
  Future<Uint8List> read(int offset, int length) async {
    final bytes = await super.read(offset, length);
    final cut = cutFrom;
    if (cut == null || offset < cut || bytes.isEmpty) return bytes;
    return Uint8List.sublistView(bytes, 0, bytes.length - 1);
  }
}

/// An archive of [root] as its uncompressed root directory and nothing else.
Uint8List _withRoot(List<int> root) {
  const headerLength = 127;
  final header = ByteData(headerLength);
  'PMTiles'.codeUnits.asMap().forEach(header.setUint8);
  header.setUint8(7, 3);
  void u64(int at, int v) => header.setUint64(at, v, Endian.little);
  u64(8, headerLength);
  u64(16, root.length);
  u64(40, headerLength + root.length);
  u64(56, headerLength + root.length);
  header
    ..setUint8(96, 1) // clustered
    ..setUint8(97, 1) // directories uncompressed
    ..setUint8(98, 1)
    ..setUint8(99, 4);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...root]);
}

/// A hand-built archive with tiles 0..40 split over two gzip leaf
/// directories (ids 0-20 and 21-40), each tile one entry.
Uint8List _withLeaves() {
  List<int> varint(int v) {
    final out = <int>[];
    while (v >= 0x80) {
      out.add((v & 0x7f) | 0x80);
      v >>= 7;
    }
    out.add(v);
    return out;
  }

  List<int> directory(List<(int, int, int, int)> entries) {
    final out = <int>[...varint(entries.length)];
    var last = 0;
    for (final e in entries) {
      out.addAll(varint(e.$1 - last));
      last = e.$1;
    }
    for (final e in entries) {
      out.addAll(varint(e.$4));
    }
    for (final e in entries) {
      out.addAll(varint(e.$3));
    }
    for (final e in entries) {
      out.addAll(varint(e.$2 + 1));
    }
    return const GZipEncoder().encodeBytes(out);
  }

  final data = <int>[];
  final entries = <(int, int, int, int)>[]; // id, offset, length, run
  for (var id = 0; id <= 40; id++) {
    final bytes = 'tile $id'.codeUnits;
    entries.add((id, data.length, bytes.length, 1));
    data.addAll(bytes);
  }
  final leafA = directory(entries.sublist(0, 21));
  final leafB = directory(entries.sublist(21));
  final root = directory([
    (0, 0, leafA.length, 0),
    (21, leafA.length, leafB.length, 0),
  ]);
  const headerLength = 127;
  const rootOffset = headerLength;
  final leafOffset = rootOffset + root.length;
  final leafLength = leafA.length + leafB.length;
  final dataOffset = leafOffset + leafLength;
  final header = ByteData(headerLength);
  'PMTiles'.codeUnits.asMap().forEach(header.setUint8);
  header.setUint8(7, 3);
  void u64(int at, int v) => header.setUint64(at, v, Endian.little);
  u64(8, rootOffset);
  u64(16, root.length);
  u64(40, leafOffset);
  u64(48, leafLength);
  u64(56, dataOffset);
  u64(64, data.length);
  header
    ..setUint8(96, 1) // clustered
    ..setUint8(97, 2) // gzip directories
    ..setUint8(98, 1) // tiles uncompressed
    ..setUint8(99, 4) // webp
    ..setUint8(100, 0)
    ..setUint8(101, 3);
  return Uint8List.fromList([
    ...header.buffer.asUint8List(),
    ...root,
    ...leafA,
    ...leafB,
    ...data,
  ]);
}
