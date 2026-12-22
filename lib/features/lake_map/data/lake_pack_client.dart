import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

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

/// A release of the lake pack as fetched: the manifest, its outlines, and
/// the bytes both were read from.
class LakePackRelease {
  const LakePackRelease({
    required this.manifest,
    required this.outlines,
    required this.manifestSource,
    required this.outlinesSource,
  });

  final LakePackManifest manifest;
  final List<LakeOutline> outlines;

  /// The manifest as published (UTF-8 text).
  final String manifestSource;

  /// The outlines file as published; empty when the release has none.
  final List<int> outlinesSource;
}

/// Fetches the lake pack's manifest and the outlines file it links.
class LakePackClient {
  LakePackClient({
    http.Client? client,
    Uri? url,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client(),
       _url = url ?? Uri.parse(kLakePackManifestUrl);

  final http.Client _client;
  final Uri _url;

  /// The longest wait for a response to start and between two chunks of its
  /// body: a slow download that keeps arriving is not cut off.
  final Duration timeout;

  void close() => _client.close();

  /// Null when nothing is published (HTTP 404).
  Future<LakePackManifest?> fetchManifest() async {
    final bytes = await _get(_url, maxBytes: kLakePackManifestMaxBytes);
    if (bytes == null) return null;
    return await _parseManifest(_manifestText(bytes));
  }

  /// The outlines of [manifest], verified against its size and checksum;
  /// empty when the release has none.
  Future<List<LakeOutline>> fetchOutlines(LakePackManifest manifest) async {
    final bytes = await _outlinesBytes(manifest);
    return bytes == null ? const [] : _parseOutlines(bytes);
  }

  /// The published release: the manifest and its verified outlines, with the
  /// bytes they were read from, so they can be kept on the device. Null when
  /// nothing is published (HTTP 404).
  ///
  /// The pack updates its release in place, so outlines that are missing or
  /// do not match may mean the manifest was replaced after it was read: it
  /// is read once more, and when it changed, the outlines it now names are
  /// fetched. An unchanged manifest means the file really is wrong, which
  /// costs one request more, not a loop.
  Future<LakePackRelease?> fetchRelease() async {
    final bytes = await _get(_url, maxBytes: kLakePackManifestMaxBytes);
    if (bytes == null) return null;
    var source = _manifestText(bytes);
    var manifest = await _parseManifest(source);
    List<int>? outlines;
    try {
      outlines = await _outlinesBytes(manifest);
    } on LakePackException catch (e) {
      if (e.reason != LakePackFailure.missing &&
          e.reason != LakePackFailure.checksumMismatch) {
        rethrow;
      }
      final again = await _get(_url, maxBytes: kLakePackManifestMaxBytes);
      if (again == null) return null;
      final againSource = _manifestText(again);
      // The same text is the same manifest: no second parse, no deep
      // comparison of thousands of waters.
      if (againSource == source) rethrow;
      final replaced = await _parseManifest(againSource);
      if (replaced == manifest) rethrow;
      source = againSource;
      manifest = replaced;
      outlines = await _outlinesBytes(manifest);
    }
    return LakePackRelease(
      manifest: manifest,
      outlines: outlines == null ? const [] : _parseOutlines(outlines),
      manifestSource: source,
      outlinesSource: outlines ?? const [],
    );
  }

  // Always UTF-8: release assets come without a charset, and
  // `response.body` would then read lake names as Latin-1.
  static String _manifestText(List<int> bytes) =>
      utf8.decode(bytes, allowMalformed: true);

  /// Off the UI isolate: a release manifest is over a megabyte (#6032).
  static Future<LakePackManifest> _parseManifest(String source) async {
    try {
      return await LakePackManifest.parseOffIsolate(source);
    } on LakePackManifestException catch (e) {
      throw LakePackException(
        e.reason == LakePackManifestFailure.unsupportedFormat
            ? LakePackFailure.unsupportedFormat
            : LakePackFailure.malformed,
        e.detail,
      );
    }
  }

  /// The verified bytes of [manifest]'s outlines, or null when it has none.
  Future<List<int>?> _outlinesBytes(LakePackManifest manifest) async {
    final asset = manifest.outlines;
    if (asset == null) return null;
    if (asset.size > kLakePackOutlinesMaxBytes) {
      throw LakePackException(
        LakePackFailure.tooLarge,
        'outlines: ${asset.size} bytes declared',
      );
    }
    // A body longer than declared cannot match the checksum: reading stops
    // there, and it is a mismatch like any other (outlines replaced under
    // the manifest), not a file too large to read.
    final Uint8List? bytes;
    try {
      bytes = await _get(asset.url, maxBytes: asset.size);
    } on LakePackException catch (e) {
      if (e.reason != LakePackFailure.tooLarge) rethrow;
      throw LakePackException(
        LakePackFailure.checksumMismatch,
        'outlines: longer than the ${asset.size} bytes declared',
      );
    }
    if (bytes == null) {
      throw const LakePackException(
        LakePackFailure.missing,
        'outlines: HTTP 404',
      );
    }
    if (bytes.length != asset.size ||
        sha256.convert(bytes).toString() != asset.sha256) {
      throw LakePackException(
        LakePackFailure.checksumMismatch,
        'outlines: ${bytes.length} bytes',
      );
    }
    return bytes;
  }

  static List<LakeOutline> _parseOutlines(List<int> bytes) {
    try {
      return LakeOutline.parseCollection(utf8.decode(bytes));
    } on LakeOutlineException catch (e) {
      throw LakePackException(LakePackFailure.malformed, e.detail);
    } on FormatException catch (e) {
      throw LakePackException(LakePackFailure.malformed, e.message);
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
