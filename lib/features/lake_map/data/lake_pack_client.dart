import 'dart:async';
import 'dart:convert';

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
  final Duration timeout;

  void close() => _client.close();

  /// Null when nothing is published (HTTP 404).
  Future<LakePackManifest?> fetchManifest() async {
    final bytes = await _get(_url);
    if (bytes == null) return null;
    return _parseManifest(_manifestText(bytes));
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
  Future<LakePackRelease?> fetchRelease() async {
    final bytes = await _get(_url);
    if (bytes == null) return null;
    final source = _manifestText(bytes);
    final manifest = _parseManifest(source);
    final outlines = await _outlinesBytes(manifest);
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

  static LakePackManifest _parseManifest(String source) {
    try {
      return LakePackManifest.parse(source);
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
    final bytes = await _get(asset.url);
    if (bytes == null) {
      throw const LakePackException(LakePackFailure.httpStatus, 'HTTP 404');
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
