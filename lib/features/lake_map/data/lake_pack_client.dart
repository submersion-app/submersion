import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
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

/// The most bytes the app reads for a manifest; the v0 manifest has 27 KB.
const int kLakePackManifestMaxBytes = 1024 * 1024;

/// The most bytes the app reads for an outlines file, whatever the manifest
/// declares; outlines-r3 has 1.1 MB. A wrong file at the URL (a lake's
/// PMTiles archive runs to hundreds of MB) is cut off there, or at the size
/// the manifest declares, before it fills memory.
const int kLakePackOutlinesMaxBytes = 32 * 1024 * 1024;

enum LakePackFailure {
  network,
  httpStatus,

  /// The manifest is a schema this build does not know.
  unsupportedFormat,

  /// The manifest or the outlines file is broken.
  malformed,

  /// A file does not match the size or checksum the manifest gives.
  checksumMismatch,

  /// A file is longer than the manifest declares or than the app reads.
  tooLarge,

  /// A file the manifest names is not published (HTTP 404).
  missing,
}

class LakePackException implements Exception {
  const LakePackException(this.reason, [this.detail, this.statusCode]);

  final LakePackFailure reason;
  final String? detail;

  /// The HTTP status, for [LakePackFailure.httpStatus].
  final int? statusCode;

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

  /// The longest wait for a response to start and between two chunks of its
  /// body: a slow download that keeps arriving is not cut off.
  final Duration timeout;

  /// Where the last fetched files are kept; null keeps nothing.
  final Future<Directory?> Function()? store;

  static const _manifestFile = 'manifest.json';

  /// A manifest fetched but not kept yet: kept once its outlines are on
  /// disk, so the kept manifest always names outlines that are kept too.
  ({LakePackManifest manifest, List<int> bytes})? _pending;

  /// The manifests [fetchManifest] answered with from disk, not the network.
  final Expando<bool> _keptAnswers = Expando('lakePackKeptAnswer');

  void close() => _client.close();

  /// Whether [manifest] is a copy [fetchManifest] read from disk because the
  /// fetch failed, rather than what the release publishes now: a caller
  /// keeps such an answer only while it is used, so the pack is fetched
  /// again once the connection is back.
  bool isKeptCopy(LakePackManifest manifest) => _keptAnswers[manifest] ?? false;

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
      final bytes = await _get(_url, maxBytes: kLakePackManifestMaxBytes);
      if (bytes == null) return await _keptManifest();
      final manifest = _parseManifest(bytes);
      // Kept only once it parsed, so a broken file never replaces a good
      // one, and only with its outlines (see [fetchOutlines]): replacing
      // the kept manifest first would leave a pair that cannot be used
      // offline if the outlines then fail to download.
      if (manifest.outlines == null) {
        _pending = null;
        await _keep(_manifestFile, bytes);
      } else {
        _pending = (manifest: manifest, bytes: bytes);
      }
      return manifest;
    } on LakePackException catch (e) {
      failure = e;
    }
    final kept = await _keptManifest();
    if (kept != null) return kept;
    throw failure;
  }

  /// The kept manifest, marked as such ([isKeptCopy]), or null when none is
  /// kept or it no longer parses.
  Future<LakePackManifest?> _keptManifest() async {
    final kept = await _read(_manifestFile);
    if (kept == null) return null;
    try {
      final manifest = _parseManifest(kept);
      _keptAnswers[manifest] = true;
      return manifest;
    } on LakePackException {
      return null;
    }
  }

  static LakePackManifest _parseManifest(List<int> bytes) {
    try {
      // Always UTF-8: release assets come without a charset, and
      // `response.body` would then read lake names as Latin-1.
      return LakePackManifest.parse(
        utf8.decode(bytes, allowMalformed: true),
        // A pack built locally is tested over the pipeline's plain-http
        // test server; release builds take https only.
        allowLoopbackHttp: kDebugMode,
      );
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
  /// empty when the release has none. A failure that may pass (no
  /// connection, a server error) falls back to the kept copy, as
  /// [fetchManifest] does. A file that is gone, or no longer matches, is
  /// reported: it may mean the release moved on, which the caller checks
  /// before reading the kept copy with [keptOutlines]. With the outlines on
  /// disk, a [manifest] just fetched is kept too, and only then are older
  /// outlines files removed.
  Future<List<LakeOutline>> fetchOutlines(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return const [];
    if (asset.size > kLakePackOutlinesMaxBytes) {
      throw LakePackException(
        LakePackFailure.tooLarge,
        'outlines: ${asset.size} bytes declared',
      );
    }
    final name = _outlinesName(asset);
    final LakePackException failure;
    try {
      // A body longer than declared cannot match the checksum: reading
      // stops there.
      final bytes = await _get(asset.url, maxBytes: asset.size);
      if (bytes == null) {
        throw const LakePackException(
          LakePackFailure.missing,
          'outlines: HTTP 404',
        );
      }
      final outlines = _parseOutlines(bytes, asset);
      if (await _keep(name, bytes)) await _keepPending(manifest, name);
      return outlines;
    } on LakePackException catch (e) {
      failure = e;
    }
    if (!replacedOrGone(failure)) {
      final kept = await keptOutlines(manifest);
      if (kept != null) return kept;
    }
    throw failure;
  }

  /// Whether [e] says the file at the URL is gone or is not the one the
  /// manifest names (a body longer than declared included).
  static bool replacedOrGone(LakePackException e) => switch (e.reason) {
    LakePackFailure.missing ||
    LakePackFailure.checksumMismatch ||
    LakePackFailure.tooLarge => true,
    _ => false,
  };

  /// The verified outlines of [manifest] kept on disk, without the network;
  /// null when none are kept or they do not match. A [manifest] just
  /// fetched is kept with them, as [fetchOutlines] does.
  Future<List<LakeOutline>?> keptOutlines(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return const [];
    final name = _outlinesName(asset);
    final kept = await _read(name);
    if (kept == null) return null;
    try {
      final outlines = _parseOutlines(kept, asset);
      await _keepPending(manifest, name);
      return outlines;
    } on LakePackException {
      return null;
    }
  }

  /// Keeps [manifest] if it is the one [fetchManifest] last fetched, now
  /// that its outlines are kept as [outlinesName]; then removes the outlines
  /// files of older manifests, which no kept manifest names any more.
  Future<void> _keepPending(
    LakePackManifest manifest,
    String outlinesName,
  ) async {
    final pending = _pending;
    if (pending == null || !identical(pending.manifest, manifest)) return;
    _pending = null;
    if (await _keep(_manifestFile, pending.bytes)) {
      await _removeOthers('outlines-', keep: outlinesName);
    }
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

  /// Keeps [bytes] as [name]; true when it is kept. Best effort, never
  /// throws: a failure only means no copy for the next time offline.
  Future<bool> _keep(String name, List<int> bytes) async {
    try {
      final dir = await store?.call();
      if (dir == null) return false;
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, name));
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      return true;
    } on Object {
      return false; // nothing kept this time
    }
  }

  /// Removes the kept files starting with [prefix] other than [keep] (an
  /// older revision). Best effort, never throws.
  Future<void> _removeOthers(String prefix, {required String keep}) async {
    try {
      final dir = await store?.call();
      if (dir == null || !await dir.exists()) return;
      await for (final e in dir.list()) {
        final base = p.basename(e.path);
        if (e is File && base.startsWith(prefix) && base != keep) {
          await e.delete();
        }
      }
    } on Object {
      // Removed on a later fetch.
    }
  }

  /// The body, or null on HTTP 404. A body over [maxBytes] is refused by its
  /// Content-Length or as it streams in, never held in memory whole.
  Future<Uint8List?> _get(Uri url, {required int maxBytes}) async {
    final http.StreamedResponse response;
    try {
      response = await _client.send(http.Request('GET', url)).timeout(timeout);
    } on TimeoutException {
      throw const LakePackException(LakePackFailure.network, 'timeout');
    } on Exception catch (e) {
      throw LakePackException(LakePackFailure.network, '$e');
    }
    final status = response.statusCode;
    final declared = response.contentLength;
    if (status != 200 || (declared != null && declared > maxBytes)) {
      // Lets the connection go without reading the body.
      unawaited(response.stream.listen(null).cancel());
      if (status == 404) return null;
      if (status != 200) {
        throw LakePackException(
          LakePackFailure.httpStatus,
          'HTTP $status',
          status,
        );
      }
      throw LakePackException(LakePackFailure.tooLarge, '$declared bytes');
    }
    final body = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        body.add(chunk);
        if (body.length > maxBytes) {
          throw LakePackException(
            LakePackFailure.tooLarge,
            'over $maxBytes bytes',
          );
        }
      }
    } on LakePackException {
      rethrow;
    } on TimeoutException {
      throw const LakePackException(LakePackFailure.network, 'timeout');
    } on Exception catch (e) {
      throw LakePackException(LakePackFailure.network, '$e');
    }
    return body.takeBytes();
  }
}
