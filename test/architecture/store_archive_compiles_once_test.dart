// pre-push: scans ios/fastlane/ macos/fastlane/
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The App Store `build` lanes compile the app once, in the archive (#6268).
///
/// `flutter build ios` without `--config-only` compiles the whole app, and
/// the archive that follows compiles it again from its own derived data. The
/// iOS lane did that, and a Beta run on a slow runner ran out its 60 minute
/// job limit during the final export with nothing left to compile.

/// The body of the `build` lane in [fastfile], comment lines dropped. Read by
/// line, so a Windows checkout with CRLF endings parses the same.
String buildLane(File fastfile) {
  final lines = fastfile.readAsLinesSync();
  final start = lines.indexOf('  lane :build do');
  expect(start, isNonNegative, reason: 'no `lane :build do` found');
  return lines
      .skip(start + 1)
      .takeWhile((line) => line != '  end')
      .where((line) => !line.trimLeft().startsWith('#'))
      .join('\n');
}

void main() {
  for (final (platform, archiveAction) in [
    ('ios', 'build_ios_app('),
    ('macos', 'build_mac_app('),
  ]) {
    test('the $platform build lane leaves compiling to the archive', () {
      final lane = buildLane(File(p.join(platform, 'fastlane', 'Fastfile')));
      final builds = lane
          .split('\n')
          .where((line) => line.contains('flutter build $platform'))
          .toList();

      expect(lane, contains(archiveAction));
      expect(
        builds,
        hasLength(1),
        reason: 'one flutter build writes the settings the archive reads',
      );
      expect(
        builds.single,
        contains('--config-only'),
        reason:
            'without --config-only the app is compiled here and again by '
            '$archiveAction...), which can run out the CI job limit',
      );
    });
  }
}
