import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  /// The manifest, or a file it names, is not published (HTTP 404).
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

  /// The kept manifest: its outlines are kept too.
  static const _manifestFile = 'manifest.json';

  /// A newer manifest whose outlines are not kept yet. It replaces
  /// [_manifestFile] once they are, so a connection lost in between leaves
  /// the previous manifest and outlines usable together.
  static const _nextManifestFile = 'manifest.next.json';

  static const _outlinesPrefix = 'outlines-';

  /// The manifest last fetched from the network, as against one read from
  /// disk; see [fetchedLive].
  LakePackManifest? _live;

  final StreamController<LakePackManifest> _liveManifests =
      StreamController.broadcast();

  /// Each manifest fetched from the network that differs from the one
  /// before, once it is kept on disk: what was cached or derived from an
  /// earlier release can be refreshed then, whichever screen fetched it.
  Stream<LakePackManifest> get liveManifests => _liveManifests.stream;

  /// Named by revision: the manifest read from disk names the same file.
  static String _outlinesName(LakePackAsset asset) =>
      '$_outlinesPrefix${asset.revision}.geojson';

  void close() {
    _client.close();
    unawaited(_liveManifests.close());
  }

  /// The published manifest. When the fetch fails (no connection, a server
  /// error, a page that is no manifest, as a captive portal sends, or HTTP
  /// 404, which the release also answers while the pack re-uploads
  /// manifest.json), the newest copy kept is read
  /// instead: a newer manifest still waiting for its outlines before the
  /// kept pair, since lakes may have been downloaded from it, and
  /// [fetchOutlines] locates its lakes with the kept outlines meanwhile.
  /// Else the failure is thrown, a 404 as [LakePackFailure.missing]: never
  /// null, which would read as no pack, and let other sources' grids be
  /// cached as final for its lakes during the re-upload.
  Future<LakePackManifest?> fetchManifest() async {
    final LakePackException failure;
    try {
      final bytes = await _get(_url, maxBytes: kLakePackManifestMaxBytes);
      if (bytes == null) {
        throw const LakePackException(
          LakePackFailure.missing,
          'manifest: HTTP 404',
        );
      }
      final manifest = _parseManifest(bytes);
      final changed = manifest != _live;
      _live = manifest;
      // Kept only once it parsed, so a broken file never replaces a good
      // one; with outlines to match, only as the next copy until
      // fetchOutlines has kept them.
      if (manifest.outlines == null) {
        await _keep(_manifestFile, bytes);
        // A next copy left from an earlier release is older than this one.
        await _drop(_nextManifestFile);
      } else {
        await _keep(_nextManifestFile, bytes);
      }
      // Once kept, so a listener reading the kept manifests finds it.
      if (changed) _liveManifests.add(manifest);
      return manifest;
    } on LakePackException catch (e) {
      failure = e;
    }
    return await _readManifest(_nextManifestFile) ??
        await _readManifest(_manifestFile) ??
        (throw failure);
  }

  /// Whether [manifest] is the one this client last fetched from the
  /// network, as against a copy read from disk, which can be older than
  /// what was read before it went offline.
  bool fetchedLive(LakePackManifest manifest) =>
      _live != null && manifest == _live;

  /// The manifest kept on disk, read without a network call: the one whose
  /// outlines are kept too, else a newer one fetched without them. Null when
  /// none is kept or readable; never throws.
  Future<LakePackManifest?> keptManifest() async =>
      await _readManifest(_manifestFile) ??
      await _readManifest(_nextManifestFile);

  /// Every manifest kept on disk, read without a network call: the kept
  /// pair's and a newer one waiting for its outlines. Empty when none is
  /// kept or readable; never throws.
  Future<List<LakePackManifest>> keptManifests() async => [
    ?await _readManifest(_manifestFile),
    ?await _readManifest(_nextManifestFile),
  ];

  Future<LakePackManifest?> _readManifest(String name) async {
    final bytes = await _read(name);
    if (bytes == null) return null;
    try {
      return _parseManifest(bytes);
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
  /// empty when the release has none. Once they are kept, [manifest]
  /// becomes the kept manifest.
  ///
  /// When the fetch fails, the kept copy of these outlines is read, else
  /// those of the kept manifest: water ids are stable across releases, so
  /// an older revision still locates the lakes. Else the failure is thrown.
  Future<List<LakeOutline>> fetchOutlines(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return const [];
    final name = _outlinesName(asset);
    final LakePackException failure;
    try {
      if (asset.size > kLakePackOutlinesMaxBytes) {
        throw LakePackException(
          LakePackFailure.tooLarge,
          'outlines: ${asset.size} bytes declared',
        );
      }
      // A body longer than declared cannot match the checksum: reading stops
      // there.
      final bytes = await _get(asset.url, maxBytes: asset.size);
      if (bytes == null) {
        throw const LakePackException(
          LakePackFailure.missing,
          'outlines: HTTP 404',
        );
      }
      final outlines = _parseOutlines(bytes, asset);
      await _keep(name, bytes);
      await _promote(manifest, outlines: name);
      return outlines;
    } on LakePackException catch (e) {
      failure = e;
    }
    final keptAsset = (await keptManifest())?.outlines;
    for (final candidate in <LakePackAsset>{asset, ?keptAsset}) {
      final kept = await _read(_outlinesName(candidate));
      if (kept == null) continue;
      try {
        return _parseOutlines(kept, candidate);
      } on LakePackException {
        // This copy is no use either: try the next one.
      }
    }
    throw failure;
  }

  /// Makes [manifest] the kept manifest when it is the next copy waiting
  /// for its [outlines], then removes the outlines no kept manifest names
  /// any more. Best effort, never throws: the previous pair then stays.
  Future<void> _promote(
    LakePackManifest manifest, {
    required String outlines,
  }) async {
    try {
      final dir = await store?.call();
      if (dir == null) return;
      if (await _readManifest(_nextManifestFile) == manifest) {
        await File(
          p.join(dir.path, _nextManifestFile),
        ).rename(p.join(dir.path, _manifestFile));
      }
      final keptAsset = (await keptManifest())?.outlines;
      final keep = {outlines, if (keptAsset != null) _outlinesName(keptAsset)};
      await for (final e in dir.list()) {
        final base = p.basename(e.path);
        if (e is File &&
            base.startsWith(_outlinesPrefix) &&
            !keep.contains(base)) {
          await e.delete();
        }
      }
    } on Object {
      // Nothing changed this time.
    }
  }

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

  /// Keeps [bytes] as [name]. Best effort, never throws: a failure only
  /// means no copy for the next time offline.
  Future<void> _keep(String name, List<int> bytes) async {
    try {
      final dir = await store?.call();
      if (dir == null) return;
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, name));
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    } on Object {
      // Nothing kept this time.
    }
  }

  /// Removes the kept copy of [name]. Best effort, never throws.
  Future<void> _drop(String name) async {
    try {
      final dir = await store?.call();
      if (dir == null) return;
      final file = File(p.join(dir.path, name));
      if (await file.exists()) await file.delete();
    } on Object {
      // Left for the next fetch.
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
