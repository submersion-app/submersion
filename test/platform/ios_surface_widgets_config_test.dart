import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/presentation/services/no_fly_link_dispatcher.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import 'plist_test_helpers.dart';

/// Guards the wiring of the SurfaceWidgets extension (issue #5255), which no
/// test that runs Dart code would notice breaking: file assertions, like
/// `ios_scene_lifecycle_config_test.dart`.

final _extensionDir = p.join('ios', 'SurfaceWidgets');
const _appGroup = 'group.app.submersion';

String _read(List<String> parts) =>
    File(p.joinAll(parts)).readAsStringSync().replaceAll('\r\n', '\n');

/// The block of [project] that defines the target [name].
String _target(String project, String name) => RegExp(
  '/\\* $name \\*/ = \\{\n\\s*isa = PBXNativeTarget;.*?\n\t\t\\};',
  dotAll: true,
).firstMatch(project)!.group(0)!;

/// The build settings blocks of the target [name], one per configuration.
List<String> _settings(String project, String name) {
  final listId = RegExp(
    r'buildConfigurationList = (\w+)',
  ).firstMatch(_target(project, name))!.group(1)!;
  final list = RegExp(
    '$listId /\\*[^\n]*\\*/ = \\{.*?\n\t\t\\};',
    dotAll: true,
  ).allMatches(project).last.group(0)!;
  final ids = RegExp(
    r'(\w+) /\* (?:Debug|Release|Profile) \*/',
  ).allMatches(list).map((match) => match.group(1)!);
  return [
    for (final id in ids)
      RegExp(
        '$id /\\*[^\n]*\\*/ = \\{\n.*?\n\t\t\\};',
        dotAll: true,
      ).firstMatch(project)!.group(0)!,
  ];
}

void main() {
  final project = _read(['ios', 'Runner.xcodeproj', 'project.pbxproj']);

  test('Runner embeds the extension before Thin Binary', () {
    // After it, Xcode reports a dependency cycle.
    final runner = _target(project, 'Runner');
    final embed = runner.indexOf('/* Embed Foundation Extensions */');

    expect(embed, isPositive);
    expect(embed, lessThan(runner.indexOf('/* Thin Binary */')));
  });

  test('the extension has its own bundle ID and iOS floor in every build', () {
    final settings = _settings(project, 'SurfaceWidgets');

    expect(settings, hasLength(3));
    for (final block in settings) {
      expect(
        block,
        contains('PRODUCT_BUNDLE_IDENTIFIER = app.submersion.SurfaceWidgets;'),
      );
      expect(block, contains('IPHONEOS_DEPLOYMENT_TARGET = 16.2;'));
      expect(block, contains('APPLICATION_EXTENSION_API_ONLY = YES;'));
    }
    for (final block in _settings(project, 'Runner')) {
      expect(block, isNot(contains('IPHONEOS_DEPLOYMENT_TARGET')));
    }
    expect(
      RegExp('IPHONEOS_DEPLOYMENT_TARGET = 15.0;').allMatches(project),
      hasLength(3),
    );
  });

  test('app and extension share the App Group', () {
    for (final path in [
      p.join('ios', 'Runner', 'Runner.entitlements'),
      p.join(_extensionDir, 'SurfaceWidgets.entitlements'),
    ]) {
      final groups = plistValue(path, 'com.apple.security.application-groups')!;
      expect(
        groups.childElements.map((group) => group.innerText),
        contains(_appGroup),
        reason: path,
      );
    }
    expect(
      _read(['ios', 'Shared', 'SurfacePayload.swift']),
      contains('"$_appGroup"'),
    );
  });

  test("the extension carries the app's version and build number", () {
    // App Store Connect refuses an app whose extension differs.
    final info = p.join(_extensionDir, 'Info.plist');
    expect(
      plistValue(info, 'CFBundleShortVersionString')!.innerText,
      r'$(FLUTTER_BUILD_NAME)',
    );
    expect(
      plistValue(info, 'CFBundleVersion')!.innerText,
      r'$(FLUTTER_BUILD_NUMBER)',
    );

    // From Flutter's settings alone: the Pods ones would link every plugin
    // into the extension.
    final includes = _read([
      _extensionDir,
      'SurfaceWidgets.xcconfig',
    ]).split('\n').where((line) => line.startsWith('#include'));
    expect(includes, ['#include "../Flutter/Generated.xcconfig"']);
  });

  test('the app declares Live Activities', () {
    expect(
      plistValue(
        p.join('ios', 'Runner', 'Info.plist'),
        'NSSupportsLiveActivities',
      )!.name.local,
      'true',
    );
  });

  test('Swift holds the same channel and link as Dart', () {
    expect(
      _read(['ios', 'Runner', 'SurfaceStatusHandler.swift']),
      contains('"${MethodChannelSurfaceStatusBridge.channelName}"'),
    );
    expect(
      _read(['ios', 'Shared', 'SurfacePayload.swift']),
      contains('"$kNoFlyLink"'),
    );
  });

  test('what iOS shows before the app has run is in every language', () {
    final catalog =
        jsonDecode(_read([_extensionDir, 'Localizable.xcstrings']))
            as Map<String, dynamic>;
    final strings = catalog['strings'] as Map<String, dynamic>;
    final languages = {
      for (final locale in AppLocalizations.supportedLocales)
        locale.languageCode == 'zh' ? 'zh-Hans' : locale.languageCode,
    };

    expect(languages, hasLength(12));
    expect(strings, hasLength(3));
    for (final MapEntry(:key, :value) in strings.entries) {
      final localizations =
          (value as Map<String, dynamic>)['localizations']
              as Map<String, dynamic>;
      expect(localizations.keys.toSet(), languages, reason: key);
    }
  });
}
