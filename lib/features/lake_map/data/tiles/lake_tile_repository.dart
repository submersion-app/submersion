import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Opens a byte source for a remote archive; tests replace it.
typedef RemoteSourceFactory = RangeSource Function(Uri url);

/// The tiles of the lake pack's waters: from the disk cache, else from an
/// offline copy of the lake, else over the network (and then cached).
///
/// One reader per water stays open, so its directories are read once.
class LakeTileRepository {
  LakeTileRepository({
    required this.cache,
    required this.offline,
    RemoteSourceFactory? remote,
  }) : _remote = remote ?? HttpRangeSource.new;

  final LakeTileCache cache;
  final LakeOfflineStore offline;
  final RemoteSourceFactory _remote;
  final Map<String, Future<_Open>> _readers = {};

  /// The tile's bytes (WebP, Terrarium-encoded elevation), or null when the
  /// archive has no tile there. Throws [RangeReadException] or
  /// [PmTilesException] when the archive cannot be read.
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    final cached = await cache.get(water, z, x, y);
    if (cached != null) return cached;
    final open = await _reader(water);
    final bytes = await open.reader.tile(z, x, y);
    if (bytes != null && !open.local) {
      await cache.put(water, z, x, y, bytes);
    }
    return bytes;
  }

  /// The archive header of [water] (zoom range, bounds).
  Future<PmTilesHeader> header(LakeWater water) async =>
      (await _reader(water)).reader.header;

  /// Drops the open reader of [water], so the next read picks up a new
  /// offline copy or its removal.
  Future<void> reopen(LakeWater water) async {
    final open = _readers.remove(water.id);
    if (open != null) await (await open).reader.close();
  }

  Future<void> close() async {
    for (final open in _readers.values) {
      try {
        await (await open).reader.close();
      } on Exception {
        // It never opened.
      }
    }
    _readers.clear();
  }

  Future<_Open> _reader(LakeWater water) {
    final key = water.id;
    final existing = _readers[key];
    if (existing != null) return existing;
    final opening = _openReader(water);
    _readers[key] = opening;
    // A failed open is not kept, so the next read tries again.
    unawaited(
      opening.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_readers[key], opening)) _readers.remove(key);
        },
      ),
    );
    return opening;
  }

  Future<_Open> _openReader(LakeWater water) async {
    final File? file = await offline.fileFor(water);
    final source = file != null
        ? FileRangeSource(file)
        : _remote(water.asset.url);
    return _Open(await PmTilesReader.open(source), local: file != null);
  }
}

class _Open {
  const _Open(this.reader, {required this.local});

  final PmTilesReader reader;
  final bool local;
}
