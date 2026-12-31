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

  /// Ends the file one byte before every read's end: an archive shorter
  /// than its directories say.
  bool short = false;

  @override
  Future<Uint8List> read(int offset, int length) async {
    reads++;
    final end = (offset + length - (short ? 1 : 0)).clamp(0, bytes.length);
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

    test('an archive of other tiles than WebP is refused', () async {
      for (final type in [0, 1, 2, 3, 5]) {
        final bytes = Uint8List.fromList(_fixture('tiny.pmtiles'));
        bytes[99] = type;
        await expectLater(
          PmTilesReader.open(_MemorySource(bytes)),
          throwsA(isA<PmTilesException>()),
          reason: 'tile type $type',
        );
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

    test('an archive that ends before a tile or leaf is unreadable', () async {
      // A source returns fewer bytes only at the end of the file (one that
      // cannot tell refuses the read as transient), so a short read is an
      // archive shorter than its directories say: asking again would fail
      // every resolve for good. A cut tile is not returned either.
      final tiny = _MemorySource(_fixture('tiny.pmtiles'));
      final reader = await PmTilesReader.open(tiny);
      tiny.short = true;
      await expectLater(reader.tile(1, 0, 0), throwsA(isA<PmTilesException>()));
      final leaves = _MemorySource(_withLeaves());
      final leafReader = await PmTilesReader.open(leaves);
      leaves.short = true;
      await expectLater(
        leafReader.tile(2, 1, 1),
        throwsA(isA<PmTilesException>()),
      );
    });

    test('an archive that ends in its header or root is unreadable', () async {
      final archive = _fixture('tiny.pmtiles');
      // Inside the header, and inside the root directory (127 + 31 bytes)
      // of an archive whose header says it goes on to byte 404.
      for (final cut in [100, 150]) {
        await expectLater(
          PmTilesReader.open(_MemorySource(archive.sublist(0, cut))),
          throwsA(isA<PmTilesException>()),
          reason: 'cut at $cut',
        );
      }
    });

    test('an empty archive is unreadable, not cut short', () async {
      await expectLater(
        PmTilesReader.open(_MemorySource(Uint8List(0))),
        throwsA(isA<PmTilesException>()),
      );
    });

    test(
      'a root past the bytes probed is unreadable, however much follows',
      () async {
        // The whole probe arrived, so asking again brings the same bytes: as
        // a read cut short, the archive was opened again on every resolve.
        const probe = PmTilesHeader.headerAndRootMax;
        final archive = Uint8List(probe * 3)
          ..setAll(0, _fixture('tiny.pmtiles'));
        ByteData.sublistView(archive)
          ..setUint64(8, probe + 100, Endian.little) // root directory offset
          ..setUint64(56, probe + 200, Endian.little) // tile data offset
          ..setUint64(64, probe, Endian.little); // tile data length
        final source = _MemorySource(archive);
        await expectLater(
          PmTilesReader.open(source),
          throwsA(isA<PmTilesException>()),
        );
        expect(source.reads, 1);
      },
    );

    test('an archive that ends where it says stays unreadable', () async {
      // The root directory runs past the end the header itself gives.
      final archive = Uint8List.fromList(_fixture('tiny.pmtiles'));
      ByteData.sublistView(archive).setUint32(16, 1000, Endian.little);
      await expectLater(
        PmTilesReader.open(_MemorySource(archive)),
        throwsA(isA<PmTilesException>()),
      );
    });

    test('tiles asked for together share one read of their leaf', () async {
      final source = _MemorySource(_withLeaves());
      final reader = await PmTilesReader.open(source);
      final before = source.reads;
      final tiles = await Future.wait([
        reader.tile(1, 0, 0),
        reader.tile(1, 1, 0),
        reader.tile(2, 0, 0),
      ]);
      expect(tiles.map(_text), [
        'tile ${tileId(1, 0, 0)}',
        'tile ${tileId(1, 1, 0)}',
        'tile ${tileId(2, 0, 0)}',
      ]);
      expect(source.reads, before + 1 + 3); // the leaf once, then each tile
    });

    test('a truncated archive fails instead of returning a cut tile', () async {
      final full = _withLeaves();
      final reader = await PmTilesReader.open(
        _MemorySource(Uint8List.sublistView(full, 0, full.length - 3)),
      );
      // The last tile of the archive, id 40, lost its last three bytes.
      final (x, y) = [
        for (var x = 0; x < 8; x++)
          for (var y = 0; y < 8; y++)
            if (tileId(3, x, y) == 40) (x, y),
      ].single;
      await expectLater(reader.tile(3, x, y), throwsA(isA<PmTilesException>()));
    });

    test('a damaged leaf directory fails as a PmTilesException', () async {
      final reader = await PmTilesReader.open(
        _MemorySource(_withLeaves(damageSecondLeaf: true)),
      );
      expect(_text(await reader.tile(0, 0, 0)), 'tile 0'); // first leaf intact
      await expectLater(
        reader.tile(3, 0, 0), // id 21, in the second leaf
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

/// A hand-built archive with tiles 0..40 split over two gzip leaf
/// directories (ids 0-20 and 21-40), each tile one entry; with
/// [damageSecondLeaf], the second leaf's bytes are garbage of the same size.
Uint8List _withLeaves({bool damageSecondLeaf = false}) {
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
  final leafB = damageSecondLeaf
      ? List.filled(directory(entries.sublist(21)).length, 0x55)
      : directory(entries.sublist(21));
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
