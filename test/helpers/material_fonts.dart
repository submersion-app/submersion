import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// The SDK's bundled Roboto fonts: under FLUTTER_ROOT when it is set,
/// otherwise found by walking up from the test binary to the SDK root.
String materialFontsDir() {
  String fontsUnder(String root) =>
      p.join(root, 'bin', 'cache', 'artifacts', 'material_fonts');
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) return fontsUnder(root);
  var dir = p.dirname(Platform.resolvedExecutable);
  while (p.dirname(dir) != dir) {
    if (Directory(fontsUnder(dir)).existsSync()) return fontsUnder(dir);
    dir = p.dirname(dir);
  }
  throw StateError('No Flutter SDK above ${Platform.resolvedExecutable}');
}

/// One of the SDK's bundled fonts by file stem, such as `Roboto-Regular`,
/// ready for a [FontLoader].
///
/// Read it in `setUpAll`, not in a `testWidgets` body: file reads there
/// deadlock under its fake clock.
Future<ByteData> materialFont(String name) async => ByteData.sublistView(
  await File(p.join(materialFontsDir(), '$name.ttf')).readAsBytes(),
);
