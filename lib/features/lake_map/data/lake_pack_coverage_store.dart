import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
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
      // As LakePackClient took it: a debug build's loopback test pack too.
      final manifest = LakePackManifest.parse(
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
      if (bytes.length != asset.size ||
          sha256.convert(bytes).toString() != asset.sha256) {
        return null;
      }
      return LakePackRelease(
        manifest: manifest,
        outlines: LakeOutline.parseCollection(utf8.decode(bytes)),
        manifestSource: source,
        outlinesSource: bytes,
      );
    } on Exception catch (e) {
      _log.warning('Kept lake pack coverage unreadable', error: e);
      return null;
    }
  }

  /// Keeps [release]: the outlines first, so a kept manifest never names
  /// outlines that are not there.
  Future<void> save(LakePackRelease release) async {
    await root.create(recursive: true);
    await _write(_outlines, release.outlinesSource);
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
