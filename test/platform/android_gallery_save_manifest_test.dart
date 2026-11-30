import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

void main() {
  // Saving an export with overlays to the gallery (issue #5143) goes through
  // gal. On Android 10 and older gal needs WRITE_EXTERNAL_STORAGE to add a
  // photo or video to an album, and Android 10 also needs the app to opt out
  // of scoped storage. Without them Save fails on those phones while it
  // works on newer ones. The permission is capped at API 29: Android 11 and
  // later save through MediaStore, and a broader write grant there would
  // only add a permission prompt nothing needs. camera_android_camerax
  // declares the same permission capped at API 28, so the app's cap must
  // replace the plugin's or the manifest merge fails the build.
  const android = 'http://schemas.android.com/apk/res/android';
  const tools = 'http://schemas.android.com/tools';
  late XmlElement manifest;

  setUpAll(() {
    manifest = XmlDocument.parse(
      File(
        p.join('android', 'app', 'src', 'main', 'AndroidManifest.xml'),
      ).readAsStringSync(),
    ).rootElement;
  });

  test('WRITE_EXTERNAL_STORAGE is declared for Android 10 and older only', () {
    final write = manifest
        .findElements('uses-permission')
        .where(
          (e) =>
              e.getAttribute('name', namespaceUri: android) ==
              'android.permission.WRITE_EXTERNAL_STORAGE',
        )
        .toList();
    expect(write, hasLength(1));
    expect(
      write.single.getAttribute('maxSdkVersion', namespaceUri: android),
      '29',
    );
    expect(
      write.single.getAttribute('replace', namespaceUri: tools),
      'android:maxSdkVersion',
    );
  });

  test('the app keeps legacy storage on Android 10', () {
    final application = manifest.findElements('application').single;
    expect(
      application.getAttribute(
        'requestLegacyExternalStorage',
        namespaceUri: android,
      ),
      'true',
    );
  });
}
