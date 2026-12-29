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

/// The lines of [buildScript] but for `//` comments. Block comments count as
/// code: a file pattern such as "**/*.jar" would look like the start of one.
Iterable<String> _code(String buildScript) => const LineSplitter()
    .convert(buildScript)
    .where((line) => !line.trimLeft().startsWith('//'));

Set<String> openVersions(String buildScript) => {
  for (final line in _code(buildScript))
    for (final match in _openVersion.allMatches(line)) match.group(1)!,
};

/// A dependency forced to one version; forcing an open one settles nothing.
final _forced = RegExp(r'force\("([\w.\-]+:[\w.\-]+):\d[\w.\-]*"\)');

/// A version kept in a variable, as the media3 one is.
final _variable = RegExp(r'val (\w+) = "([^"]*)"');

Set<String> forcedVersions(String buildScript) {
  final code = _code(buildScript).toList();
  final variables = {
    for (final line in code)
      for (final match in _variable.allMatches(line))
        match.group(1)!: match.group(2)!,
  };
  return {
    for (final line in code)
      for (final match in _forced.allMatches(
        line.replaceAllMapped(
          RegExp(r'\$(\w+)'),
          (name) => variables[name.group(1)] ?? name.group(0)!,
        ),
      ))
        match.group(1)!,
  };
}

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
        include "**/*.jar"
        implementation "com.example:between-patterns:1.2+"
        exclude "**/build"
      '''),
      {
        'androidx.test:runner',
        'com.example:any',
        'com.example:latest',
        'com.example:range',
        'com.example:between-patterns',
      },
    );
  });

  test('counts a force only when it is in effect and names one version', () {
    expect(
      forcedVersions(r'''
        force("androidx.test:runner:1.3.0")
        force("com.example:beta:2.0.0-beta01")
        force("com.example:prefix:1.2+")
        force("com.example:latest:latest.release")
        force("com.example:range:[1.0,2.0)")
        // force("com.example:comment:1.0.0")
        val fixed = "1.9.2"
        val open = "1.+"
        force("com.example:variable:$fixed")
        force("com.example:open-variable:$open")
        force("com.example:unknown-variable:$other")
      '''),
      {'androidx.test:runner', 'com.example:beta', 'com.example:variable'},
    );
  });

  test(
    'android/build.gradle.kts forces every version a plugin leaves open',
    () {
      final forced = forcedVersions(
        File(p.join('android', 'build.gradle.kts')).readAsStringSync(),
      );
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
