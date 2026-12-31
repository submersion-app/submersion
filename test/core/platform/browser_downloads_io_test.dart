import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/browser_downloads.dart';

/// The installed apps share through the system's sheet (issue #4169): their
/// variant refuses every download, but may be swept like the browser's.
void main() {
  final downloads = createBrowserDownloads();

  test('every kind of download is a programming error', () async {
    await expectLater(
      downloads.saveBytes(
        Uint8List(1),
        fileName: 'a.jpg',
        mimeType: 'image/jpeg',
      ),
      throwsUnsupportedError,
    );
    await expectLater(
      downloads.followLink(Uri.https('s3.test')),
      throwsUnsupportedError,
    );
    await expectLater(downloads.stage(sizeBytes: 1), throwsUnsupportedError);
  });

  test('there is nothing to sweep', () => downloads.sweep());
}
