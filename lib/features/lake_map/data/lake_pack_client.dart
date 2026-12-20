import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Where the lake pack's manifest is published (issue #1511): release `v0`
/// of the pack repository. It is a prerelease, which GitHub's
/// `releases/latest` skips, so the release is named. A development build
/// points it elsewhere with `--dart-define=LAKE_PACK_MANIFEST_URL=...`.
const String kLakePackManifestUrl = String.fromEnvironment(
  'LAKE_PACK_MANIFEST_URL',
  defaultValue:
      'https://github.com/submersion-app/submersion-bathymetry-pack/releases/download/v0/manifest.json',
);

enum LakePackFailure {
  network,
  httpStatus,

  /// The manifest is a schema this build does not know.
  unsupportedFormat,

  /// The manifest or the outlines file is broken.
  malformed,

  /// A file does not match the size or checksum the manifest gives.
  checksumMismatch,
}

class LakePackException implements Exception {
  const LakePackException(this.reason, [this.detail]);

  final LakePackFailure reason;
  final String? detail;

  @override
  String toString() =>
      'LakePackException(${reason.name}${detail == null ? '' : ': $detail'})';
}

/// Fetches the lake pack's manifest and the outlines file it links.
///
/// With a [store], the last manifest and outlines fetched are kept on disk
/// and read from there when the network fails, so lakes downloaded for
/// offline use still open without a connection.
class LakePackClient {
  LakePackClient({
    http.Client? client,
    Uri? url,
    this.timeout = const Duration(seconds: 30),
    this.store,
  }) : _client = client ?? http.Client(),
       _url = url ?? Uri.parse(kLakePackManifestUrl);

  final http.Client _client;
  final Uri _url;
  final Duration timeout;

  /// Where the last fetched files are kept; null keeps nothing.
  final Future<Directory?> Function()? store;

  static const _manifestFile = 'manifest.json';

  void close() => _client.close();

  /// Null when nothing is published (HTTP 404) and nothing is kept.
  ///
  /// When the fetch fails (no connection, a server error, or a page that is
  /// no manifest, as a captive portal sends), the last good copy is read
  /// instead, if one is kept; else the failure is thrown. A 404 with a kept
  /// copy also answers with it: the release is a prototype whose URLs may
  /// move, and lakes already downloaded for offline use must stay usable
  /// (and removable) when it does.
  Future<LakePackManifest?> fetchManifest() async {
    final LakePackException failure;
    try {
      final bytes = await _get(_url);
      if (bytes == null) return await _keptManifest();
      final manifest = _parseManifest(bytes);
      // Kept only once it parsed, so a broken file never replaces a good one.
      await _keep(_manifestFile, bytes);
      return manifest;
    } on LakePackException catch (e) {
      failure = e;
    }
    final kept = await _read(_manifestFile);
    if (kept != null) {
      try {
        return _parseManifest(kept);
      } on LakePackException {
        // The kept copy is no use either: report the fetch's failure.
      }
    }
    throw failure;
  }

  /// The kept manifest, or null when none is kept or it no longer parses.
  Future<LakePackManifest?> _keptManifest() async {
    final kept = await _read(_manifestFile);
    if (kept == null) return null;
    try {
      return _parseManifest(kept);
    } on LakePackException {
      return null;
    }
  }

  static LakePackManifest _parseManifest(List<int> bytes) {
    try {
      // Always UTF-8: release assets come without a charset, and
      // `response.body` would then read lake names as Latin-1.
      return LakePackManifest.parse(utf8.decode(bytes, allowMalformed: true));
    } on LakePackManifestException catch (e) {
      throw LakePackException(
        e.reason == LakePackManifestFailure.unsupportedFormat
            ? LakePackFailure.unsupportedFormat
            : LakePackFailure.malformed,
        e.detail,
      );
    }
  }

  /// The outlines of [manifest], verified against its size and checksum;
  /// empty when the release has none. Falls back to the kept copy as
  /// [fetchManifest] does.
  Future<List<LakeOutline>> fetchOutlines(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return const [];
    final name = _outlinesName(asset);
    final LakePackException failure;
    try {
      final bytes = await _get(asset.url);
      if (bytes == null) {
        throw const LakePackException(LakePackFailure.httpStatus, 'HTTP 404');
      }
      final outlines = _parseOutlines(bytes, asset);
      await _keep(name, bytes, replacing: 'outlines-');
      return outlines;
    } on LakePackException catch (e) {
      failure = e;
    }
    final kept = await _read(name);
    if (kept != null) {
      try {
        return _parseOutlines(kept, asset);
      } on LakePackException {
        // The kept copy is no use either: report the fetch's failure.
      }
    }
    throw failure;
  }

  /// Whether a verified copy of [manifest]'s outlines is kept on disk, so a
  /// lake downloaded for offline use can place the diver's sites without a
  /// connection. True when the release has no outlines.
  Future<bool> keepsOutlines(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return true;
    final kept = await _read(_outlinesName(asset));
    if (kept == null) return false;
    try {
      _parseOutlines(kept, asset);
      return true;
    } on LakePackException {
      return false;
    }
  }

  /// The manifest and outlines kept from the last fetch, read from disk
  /// only: never touches the network, so a caller that must not wait for
  /// the release endpoint can decide with them. Null when no usable pair is
  /// kept.
  Future<(LakePackManifest, List<LakeOutline>)?> kept() async {
    final bytes = await _read(_manifestFile);
    if (bytes == null) return null;
    try {
      final manifest = _parseManifest(bytes);
      final asset = manifest.outlines;
      if (asset == null) return (manifest, const <LakeOutline>[]);
      final outlines = await _read(_outlinesName(asset));
      if (outlines == null) return null;
      return (manifest, _parseOutlines(outlines, asset));
    } on LakePackException {
      return null;
    }
  }

  /// The kept outlines file of [asset], named by its checksum: the manifest
  /// read from disk names the same file.
  static String _outlinesName(LakePackAsset asset) =>
      'outlines-${asset.sha256.substring(0, 12)}.geojson';

  static List<LakeOutline> _parseOutlines(
    List<int> bytes,
    LakePackAsset asset,
  ) {
    if (bytes.length != asset.size ||
        sha256.convert(bytes).toString() != asset.sha256) {
      throw LakePackException(
        LakePackFailure.checksumMismatch,
        'outlines: ${bytes.length} bytes',
      );
    }
    try {
      return LakeOutline.parseCollection(utf8.decode(bytes));
    } on LakeOutlineException catch (e) {
      throw LakePackException(LakePackFailure.malformed, e.detail);
    } on FormatException catch (e) {
      throw LakePackException(LakePackFailure.malformed, e.message);
    }
  }

  /// The kept copy of [name], or null. Never throws: no copy is as good as
  /// an unreadable one.
  Future<List<int>?> _read(String name) async {
    try {
      final dir = await store?.call();
      if (dir == null) return null;
      final file = File(p.join(dir.path, name));
      return await file.exists() ? await file.readAsBytes() : null;
    } on Object {
      return null;
    }
  }

  /// Keeps [bytes] as [name]; with [replacing], removes the other files
  /// starting with it (an older revision). Best effort, never throws: a
  /// failure only means no copy for the next time offline.
  Future<void> _keep(String name, List<int> bytes, {String? replacing}) async {
    try {
      final dir = await store?.call();
      if (dir == null) return;
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, name));
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      if (replacing != null) {
        await for (final e in dir.list()) {
          final base = p.basename(e.path);
          if (e is File && base.startsWith(replacing) && base != name) {
            await e.delete();
          }
        }
      }
    } on Object {
      // Nothing kept this time.
    }
  }

  /// The body, or null on HTTP 404.
  Future<List<int>?> _get(Uri url) async {
    final http.Response response;
    try {
      response = await _client.get(url).timeout(timeout);
    } on TimeoutException {
      throw const LakePackException(LakePackFailure.network, 'timeout');
    } on Exception catch (e) {
      throw LakePackException(LakePackFailure.network, '$e');
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw LakePackException(
        LakePackFailure.httpStatus,
        'HTTP ${response.statusCode}',
      );
    }
    return response.bodyBytes;
  }
}
