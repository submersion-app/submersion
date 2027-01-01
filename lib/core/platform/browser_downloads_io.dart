import 'dart:typed_data';

import 'package:submersion/core/platform/browser_downloads_model.dart';

BrowserDownloads createBrowserDownloads() => const _NoBrowserDownloads();

/// The installed apps never download through a browser.
class _NoBrowserDownloads implements BrowserDownloads {
  const _NoBrowserDownloads();

  Never _refuse() => throw UnsupportedError('downloads are a browser export');

  @override
  Future<void> saveBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  }) async => _refuse();

  @override
  Future<void> followLink(Uri url) async => _refuse();

  @override
  Future<StagedDownload> stage({required int sizeBytes}) async => _refuse();

  @override
  Future<void> sweep() async {}
}
