import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/data/lake_outlines_reader.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _log = LoggerService('lakePackCoverageStore');

/// The lake pack's manifest and outlines as last fetched, kept on this
/// device (issue #1511), so the pack's coverage is known at once on the next
/// launch, offline included, without waiting on the pack host.
class LakePackCoverageStore {
  LakePackCoverageStore(this.root);

  final Directory root;

  File get _manifest => File(p.join(root.path, 'manifest.json'));
  File get _outlines => File(p.join(root.path, 'outlines.geojson'));

  /// The kept release, or null when none is kept or it no longer reads (a
  /// write cut short, a schema this build does not know).
  Future<LakePackRelease?> load() async {
    try {
      if (!await _manifest.exists()) return null;
      final source = await _manifest.readAsString();
      // Off the UI isolate: it runs at every start (#6032).
      // As LakePackClient took it: a debug build's loopback test pack too.
      final manifest = await LakePackManifest.parseOffIsolate(
        source,
        allowLoopbackHttp: kDebugMode,
      );
      final asset = manifest.outlines;
      if (asset == null) {
        return LakePackRelease(
          manifest: manifest,
          outlines: const [],
          manifestSource: source,
          outlinesSource: const [],
        );
      }
      final bytes = await _outlines.readAsBytes();
      // The manifest is written last, so outlines that do not match it are
      // a save that never finished.
      final outlines = await readLakeOutlines(bytes, asset);
      if (outlines == null) return null;
      return LakePackRelease(
        manifest: manifest,
        outlines: outlines,
        manifestSource: source,
        outlinesSource: bytes,
      );
    } on Exception catch (e) {
      _log.warning('Kept lake pack coverage unreadable', error: e);
      return null;
    }
  }

  /// When the pack last answered with the kept release: when it was saved,
  /// or [confirm]ed since. Kept as the manifest's modification time, so it
  /// goes with the copy it is about. Null when none is kept.
  Future<DateTime?> answeredAt() async {
    try {
      return await _manifest.lastModified();
    } on FileSystemException {
      return null;
    }
  }

  /// Notes that the pack answered at [at] with the release kept already.
  Future<void> confirm(DateTime at) => _manifest.setLastModified(at);

  /// Keeps [release]: the outlines first, so a kept manifest never names
  /// outlines that are not there. A release that brings no outlines file has
  /// the one kept already.
  Future<void> save(LakePackRelease release) async {
    await root.create(recursive: true);
    final outlines = release.outlinesSource;
    if (outlines != null) await _write(_outlines, outlines);
    await _write(_manifest, utf8.encode(release.manifestSource));
  }

  /// Forgets the kept release, for a pack that is no longer published.
  Future<void> clear() async {
    for (final file in [_manifest, _outlines]) {
      if (await file.exists()) await file.delete();
    }
  }

  static Future<void> _write(File file, List<int> bytes) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }
}
