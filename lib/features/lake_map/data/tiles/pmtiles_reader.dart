import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:submersion/features/lake_map/data/tiles/range_source.dart';

/// Why a PMTiles archive could not be read.
class PmTilesException implements Exception {
  const PmTilesException(this.detail);

  final String detail;

  @override
  String toString() => 'PmTilesException($detail)';
}

/// The fixed 127-byte header of a PMTiles v3 archive.
class PmTilesHeader {
  PmTilesHeader._(ByteData b)
    : rootOffset = _u64(b, 8),
      rootLength = _u64(b, 16),
      leafOffset = _u64(b, 40),
      leafLength = _u64(b, 48),
      tileDataOffset = _u64(b, 56),
      tileDataLength = _u64(b, 64),
      clustered = b.getUint8(96) == 1,
      internalCompression = b.getUint8(97),
      tileCompression = b.getUint8(98),
      tileType = b.getUint8(99),
      minZoom = b.getUint8(100),
      maxZoom = b.getUint8(101),
      minLon = b.getInt32(102, Endian.little) / 1e7,
      minLat = b.getInt32(106, Endian.little) / 1e7,
      maxLon = b.getInt32(110, Endian.little) / 1e7,
      maxLat = b.getInt32(114, Endian.little) / 1e7;

  static const length = 127;

  /// Header and root directory fit in the first 16 KiB (spec).
  static const headerAndRootMax = 16384;

  final int rootOffset;
  final int rootLength;
  final int leafOffset;
  final int leafLength;
  final int tileDataOffset;
  final int tileDataLength;
  final bool clustered;

  /// 1 none, 2 gzip, 3 brotli, 4 zstd.
  final int internalCompression;
  final int tileCompression;

  /// 1 mvt, 2 png, 3 jpeg, 4 webp, 5 avif.
  final int tileType;
  final int minZoom;
  final int maxZoom;
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;

  static int _u64(ByteData b, int at) {
    final lo = b.getUint32(at, Endian.little);
    final hi = b.getUint32(at + 4, Endian.little);
    if (hi >= 1 << 21) throw const PmTilesException('offset too large');
    return hi * 0x100000000 + lo;
  }

  static PmTilesHeader parse(Uint8List bytes) {
    if (bytes.length < length) {
      throw const PmTilesException('header too short');
    }
    if (String.fromCharCodes(bytes.sublist(0, 7)) != 'PMTiles') {
      throw const PmTilesException('not a PMTiles archive');
    }
    if (bytes[7] != 3) throw PmTilesException('version ${bytes[7]}');
    return PmTilesHeader._(ByteData.sublistView(bytes, 0, length));
  }
}

/// One directory entry: a run of tiles, or (runLength 0) a leaf directory.
class _Entry {
  const _Entry(this.tileId, this.offset, this.length, this.runLength);

  final int tileId;
  final int offset;
  final int length;
  final int runLength;
}

/// Reads tiles from a PMTiles v3 archive through a [RangeSource]
/// (https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md).
///
/// Only what the lake pack needs: clustered archives of WebP tiles, gzip or
/// no internal compression, tiles stored uncompressed or gzip-compressed. Leaf
/// directories are cached in memory, a few dozen at most.
class PmTilesReader {
  PmTilesReader._(this._source, this.header, this._root);

  final RangeSource _source;
  final PmTilesHeader header;
  final List<_Entry> _root;

  /// Leaf directories by offset, kept from the moment they are asked for:
  /// tiles requested together share one read of their leaf.
  final Map<int, Future<List<_Entry>>> _leaves = {};
  static const _maxLeaves = 64;

  /// The header's tile type for WebP, the only one this reader opens.
  static const webpTileType = 4;

  static Future<PmTilesReader> open(RangeSource source) async {
    final head = await source.read(0, PmTilesHeader.headerAndRootMax);
    // Fewer bytes than asked mean the file ends there, or the read was cut
    // short. Cut short is refused as transient: taken as an unreadable
    // archive, the lake would answer "no data" and another source's grid
    // would be cached as final for it.
    // Nothing at all is no archive (an empty file), not a cut one.
    if (head.isNotEmpty &&
        head.length < PmTilesHeader.length &&
        _magicPrefix(head)) {
      throw RangeReadException('header cut short at ${head.length} bytes');
    }
    final header = PmTilesHeader.parse(head);
    if (!header.clustered) {
      throw const PmTilesException('unclustered archive');
    }
    // The lake pack's tiles are WebP images; other tiles would reach the
    // renderer as if they were.
    if (header.tileType != webpTileType) {
      throw PmTilesException('tile type ${header.tileType}');
    }
    if (header.rootOffset + header.rootLength > head.length) {
      // The header says the file goes on past what arrived.
      if (header.tileDataOffset + header.tileDataLength > head.length) {
        throw RangeReadException('read cut short at ${head.length} bytes');
      }
      throw const PmTilesException('root directory out of range');
    }
    final root = _directory(
      _inflate(
        head.sublist(header.rootOffset, header.rootOffset + header.rootLength),
        header.internalCompression,
      ),
    );
    return PmTilesReader._(source, header, root);
  }

  /// The tile's bytes as stored (a WebP image for the lake pack), or null
  /// when the archive has no such tile.
  Future<Uint8List?> tile(int z, int x, int y) async {
    final id = tileId(z, x, y);
    var dir = _root;
    for (var depth = 0; depth < 4; depth++) {
      final entry = _find(dir, id);
      if (entry == null) return null;
      if (entry.runLength > 0) {
        final data = await _readExactly(
          header.tileDataOffset + entry.offset,
          entry.length,
        );
        return _inflate(data, header.tileCompression);
      }
      dir = await _leaf(entry.offset, entry.length);
    }
    throw const PmTilesException('directories nested too deep');
  }

  Future<void> close() => _source.close();

  /// Whether [bytes] start like a PMTiles v3 archive, as far as they go.
  static bool _magicPrefix(Uint8List bytes) {
    const magic = [0x50, 0x4d, 0x54, 0x69, 0x6c, 0x65, 0x73, 3]; // PMTiles 3
    for (var i = 0; i < bytes.length && i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }

  Future<List<_Entry>> _leaf(int offset, int length) {
    final cached = _leaves.remove(offset);
    if (cached != null) return _leaves[offset] = cached;
    final loading = _readExactly(
      header.leafOffset + offset,
      length,
    ).then((bytes) => _directory(_inflate(bytes, header.internalCompression)));
    _leaves[offset] = loading;
    if (_leaves.length > _maxLeaves) _leaves.remove(_leaves.keys.first);
    // A failed read is not kept, so the next tile tries again.
    unawaited(
      loading.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_leaves[offset], loading)) _leaves.remove(offset);
        },
      ),
    );
    return loading;
  }

  /// [length] bytes from [offset]: a cut tile must not reach the renderer
  /// or the tile cache. A short read is refused as a transient
  /// [RangeReadException], not as an unreadable archive: taken as one, the
  /// lake would answer "no data" and another source's grid would be cached
  /// as final for it, though a read cut short on the way passes.
  Future<Uint8List> _readExactly(int offset, int length) async {
    final bytes = await _source.read(offset, length);
    if (bytes.length != length) {
      throw RangeReadException(
        'archive read cut short: $length bytes at $offset, '
        'got ${bytes.length}',
      );
    }
    return bytes;
  }

  /// The entry covering [id]: the last one starting at or before it, if
  /// its run reaches it (or it is a leaf, which covers up to the next).
  static _Entry? _find(List<_Entry> dir, int id) {
    var lo = 0, hi = dir.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final e = dir[mid];
      if (e.tileId == id) return e;
      if (e.tileId < id) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (hi < 0) return null;
    final e = dir[hi];
    if (e.runLength == 0) return e;
    return id - e.tileId < e.runLength ? e : null;
  }

  static Uint8List _inflate(Uint8List bytes, int compression) =>
      switch (compression) {
        0 || 1 => bytes, // unknown (treated as none) or none
        2 => _gunzip(bytes),
        _ => throw PmTilesException('compression $compression'),
      };

  /// Damaged gzip data fails as a [PmTilesException], the type readers are
  /// told to expect, not as the decoder's own FormatException.
  static Uint8List _gunzip(Uint8List bytes) {
    try {
      return Uint8List.fromList(const GZipDecoder().decodeBytes(bytes));
    } on Exception catch (e) {
      throw PmTilesException('gzip: $e');
    }
  }

  static List<_Entry> _directory(Uint8List bytes) {
    var pos = 0;
    int varint() {
      var result = 0, shift = 0;
      while (true) {
        if (pos >= bytes.length) {
          throw const PmTilesException('directory truncated');
        }
        final b = bytes[pos++];
        result += (b & 0x7f) * (1 << shift);
        if (b < 0x80) return result;
        shift += 7;
        if (shift > 49) throw const PmTilesException('varint too long');
      }
    }

    final n = varint();
    // Every entry takes at least one byte for each of its four fields: a
    // larger count is damage, not a list to allocate.
    if (n > (bytes.length - pos) ~/ 4) {
      throw PmTilesException(
        'directory of $n entries in ${bytes.length} bytes',
      );
    }
    final ids = List<int>.filled(n, 0);
    final runs = List<int>.filled(n, 0);
    final lengths = List<int>.filled(n, 0);
    final offsets = List<int>.filled(n, 0);
    var last = 0;
    for (var i = 0; i < n; i++) {
      last += varint();
      ids[i] = last;
    }
    for (var i = 0; i < n; i++) {
      runs[i] = varint();
    }
    for (var i = 0; i < n; i++) {
      lengths[i] = varint();
    }
    for (var i = 0; i < n; i++) {
      final v = varint();
      // 0 means "right after the previous entry's data".
      offsets[i] = v == 0 && i > 0 ? offsets[i - 1] + lengths[i - 1] : v - 1;
    }
    return [
      for (var i = 0; i < n; i++)
        _Entry(ids[i], offsets[i], lengths[i], runs[i]),
    ];
  }
}

/// PMTiles tile id: tiles of all lower zooms, then the Hilbert curve index
/// of (x, y) at zoom [z].
int tileId(int z, int x, int y) {
  if (z < 0 || z > 26) throw RangeError.range(z, 0, 26, 'z');
  final n = 1 << z;
  if (x < 0 || y < 0 || x >= n || y >= n) {
    throw RangeError('tile $z/$x/$y out of range');
  }
  var acc = 0;
  for (var t = 0; t < z; t++) {
    acc += (1 << t) * (1 << t);
  }
  var d = 0, tx = x, ty = y;
  for (var s = n ~/ 2; s > 0; s ~/= 2) {
    final rx = (tx & s) > 0 ? 1 : 0;
    final ry = (ty & s) > 0 ? 1 : 0;
    d += s * s * ((3 * rx) ^ ry);
    // Rotate the quadrant.
    if (ry == 0) {
      if (rx == 1) {
        tx = n - 1 - tx;
        ty = n - 1 - ty;
      }
      final tmp = tx;
      tx = ty;
      ty = tmp;
    }
  }
  return acc + d;
}
