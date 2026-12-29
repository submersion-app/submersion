import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A dependency on an open version ("1.2+"), as `group:artifact`.
///
/// Gradle keeps its answer to "which is the newest?" for a day and then asks
/// every repository again, also when each file is cached. Maven Central
/// refused CI with HTTP 429 over that (issue #6280).
final _openVersion = RegExp(
  r'''["']([\w.\-]+:[\w.\-]+):(?:[^"'\s]*\+|latest\.\w+|[\[(\]][^"']*)["']''',
);

Set<String> openVersions(String buildScript) => {
  for (final line in const LineSplitter().convert(buildScript))
    if (!line.trimLeft().startsWith('//'))
      for (final match in _openVersion.allMatches(line)) match.group(1)!,
};

final _forced = RegExp(r'force\("([\w.\-]+:[\w.\-]+):[^"+]+"\)');

/// The Gradle build scripts of every package the app resolves, by package.
Iterable<(String, File)> _pluginBuildScripts() sync* {
  final configFile = File(p.join('.dart_tool', 'package_config.json'));
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  for (final package in config['packages'] as List<dynamic>) {
    final {'name': String name, 'rootUri': String rootUri} =
        package as Map<String, dynamic>;
    final root = configFile.absolute.uri.resolve(rootUri).toFilePath();
    for (final script in ['build.gradle', 'build.gradle.kts']) {
      final file = File(p.join(root, 'android', script));
      if (file.existsSync()) yield (name, file);
    }
  }
}

void main() {
  test('finds open versions in both Gradle languages, and only those', () {
    expect(
      openVersions('''
        api("androidx.test:runner:1.2+")
        implementation 'com.example:any:+'
        implementation "com.example:latest:latest.release"
        implementation("com.example:range:[1.0,2.0)")
        implementation("com.example:fixed:1.2.0")
        // api("com.example:comment:1+")
      '''),
      {
        'androidx.test:runner',
        'com.example:any',
        'com.example:latest',
        'com.example:range',
      },
    );
  });

  test(
    'android/build.gradle.kts forces every version a plugin leaves open',
    () {
      final forced = _forced
          .allMatches(
            File(p.join('android', 'build.gradle.kts')).readAsStringSync(),
          )
          .map((match) => match.group(1)!)
          .toSet();
      final scripts = _pluginBuildScripts().toList();
      expect(
        scripts.map((script) => script.$1),
        contains('integration_test'),
        reason: 'the plugins were not found, so nothing would be checked',
      );

      final unforced = [
        for (final (name, file) in scripts)
          for (final dependency in openVersions(file.readAsStringSync()))
            if (!forced.contains(dependency)) '$dependency, asked for by $name',
      ];

      expect(
        unforced,
        isEmpty,
        reason:
            'Gradle looks an open version up again every day, which fails the '
            'Android build when Maven Central is busy. Force the version it '
            'comes to today in android/build.gradle.kts; '
            '"gradlew :<plugin>:dependencies" shows it.',
      );
    },
  );
}
