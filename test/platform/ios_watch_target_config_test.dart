import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'plist_test_helpers.dart';

/// Guards how the Apple Watch app is wired into the iOS project (issue #637).
/// Flutter's tooling finds a watch app by the companion id in
/// `ios/<target>/Info.plist`; without it every iOS build forces the phone SDK
/// on the watch target and fails. Nothing that runs Dart code would notice any
/// of this drifting, so these are file assertions.

const _target = 'SubmersionWatch';
final _watchDir = p.join('ios', _target);
final _project = p.join('ios', 'Runner.xcodeproj', 'project.pbxproj');

String _projectSource() => File(_project).readAsStringSync();

/// The Swift files directly under ios/SubmersionWatch/[folder], recursively.
List<String> _swiftFiles(String folder) {
  final dir = Directory(p.join(_watchDir, folder));
  if (!dir.existsSync()) return const [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .map((file) => file.path)
      .where((path) => path.endsWith('.swift'))
      .toList()
    ..sort();
}

/// The build configuration blocks of the watch target: the ones that carry
/// its bundle id.
List<String> _watchConfigurations(String source) {
  final blocks = RegExp(
    r'isa = XCBuildConfiguration;.*?\n\t\t\};',
    dotAll: true,
  ).allMatches(source).map((match) => match.group(0)!);
  return blocks
      .where(
        (block) => block.contains(
          'PRODUCT_BUNDLE_IDENTIFIER = app.submersion.watchkitapp;',
        ),
      )
      .toList();
}

void main() {
  group('watch Info.plist', () {
    final info = p.join(_watchDir, 'Info.plist');

    test('names the phone app as its companion', () {
      expect(
        plistValue(info, 'WKCompanionAppBundleIdentifier')?.innerText.trim(),
        'app.submersion',
        reason:
            'Flutter detects a watch app by this key in '
            'ios/<target>/Info.plist',
      );
    });

    test('is a single-target watch app', () {
      expect(plistValue(info, 'WKApplication')?.name.local, 'true');
    });
  });

  group('Xcode project', () {
    test('has the watch target with three watchOS configurations', () {
      final source = _projectSource();
      expect(
        source,
        contains('/* $_target */ = {\n\t\t\tisa = PBXNativeTarget;'),
      );

      final configurations = _watchConfigurations(source);
      expect(configurations, hasLength(3), reason: 'Debug, Release, Profile');
      for (final block in configurations) {
        expect(block, contains('SDKROOT = watchos;'));
        // The watch app's version must match the phone app's, or the upload
        // is refused, so both come from Flutter's generated settings.
        expect(
          block,
          contains(r'MARKETING_VERSION = "$(FLUTTER_BUILD_NAME)";'),
        );
        expect(
          block,
          contains(r'CURRENT_PROJECT_VERSION = "$(FLUTTER_BUILD_NUMBER)";'),
        );
      }
    });

    test('Runner embeds the watch app before Thin Binary', () {
      final source = _projectSource();
      final runner = RegExp(
        r'/\* Runner \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);',
        dotAll: true,
      ).firstMatch(source);
      expect(runner, isNotNull);
      final phases = runner!.group(1)!;
      final embed = phases.indexOf('Embed Watch Content');
      final thin = phases.indexOf('Thin Binary');
      expect(embed, isNonNegative, reason: 'Runner must embed the watch app');
      expect(
        embed,
        lessThan(thin),
        reason: 'embedding after Thin Binary makes an Xcode build cycle',
      );
    });

    test('compiles every App and Core file, and no test file', () {
      final source = _projectSource();
      final sources = [..._swiftFiles('App'), ..._swiftFiles('Core')];
      expect(sources, isNotEmpty);
      for (final path in sources) {
        expect(
          source,
          contains('/* ${p.basename(path)} in Sources */'),
          reason: '$path is not in the watch target',
        );
      }
      for (final path in _swiftFiles('CoreTests')) {
        expect(
          source,
          isNot(contains('/* ${p.basename(path)} in Sources */')),
          reason: '$path belongs to the Swift package only',
        );
      }
    });
  });

  test('Core imports Foundation only', () {
    // Core also builds as a Swift package on macOS for `swift test`, where
    // no watch framework exists.
    final imports = RegExp(
      r'^\s*(?:@testable\s+)?import\s+(\w+)',
      multiLine: true,
    );
    for (final path in _swiftFiles('Core')) {
      final modules = imports
          .allMatches(File(path).readAsStringSync())
          .map((match) => match.group(1));
      expect(modules.toSet().difference({'Foundation'}), isEmpty, reason: path);
    }
  });
}
