// pre-push: scans android/ packages/ pubspec.lock .github/flutter-version.txt
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A version that can come to another one tomorrow: "1.2+", "latest.release"
/// or a range.
///
/// Gradle keeps its answer to "which is the newest?" for a day and then asks
/// every repository again, also when each file is cached. Maven Central
/// refused CI with HTTP 429 over that (issue #6280).
const _open = r'''(?:[^"'\s:@]*\+|latest\.\w+|[\[(\]][^"':@]*)''';

/// `"group:artifact:1.2+"`, also with a classifier or "@aar" behind it.
final _openInOneString = RegExp(
  '''["']([\\w.\\-]+:[\\w.\\-]+:$_open)(?:[:@][^"']*)?["']''',
);

/// `group: 'group', name: 'artifact', version: '1.2+'`; Kotlin has `=` there.
final _openInArguments = RegExp(
  r'''\bgroup\s*[:=]\s*["']([\w.\-]+)["']\s*,'''
  r'''\s*name\s*[:=]\s*["']([\w.\-]+)["']\s*,'''
  '''\\s*version\\s*[:=]\\s*["']($_open)["']''',
);

final _commentOrString = RegExp(
  r'//[^\n]*|/\*[\s\S]*?\*/'
  r'|"(?:\\.|[^"\\\n])*"'
  r"|'(?:\\.|[^'\\\n])*'",
);

/// [buildScript] without its comments. Strings are matched too, and kept, so
/// that neither a file pattern such as "**/*.jar" nor the slashes of a URL
/// look like the start of a comment.
String _code(String buildScript) => buildScript.replaceAllMapped(
  _commentOrString,
  (match) => match[0]!.startsWith('/') ? ' ' : match[0]!,
);

/// A version kept in a variable, in either language.
final _variable = RegExp(r'''\b(\w+)\s*=\s*["']([^"'\n]*)["']''');
final _variableInString = RegExp(r'\$\{?(?:\w+\.)*(\w+)\}?');

/// The dependencies [buildScript] asks for in an open version, each as
/// `group:artifact:version`.
Set<String> openVersions(String buildScript) {
  final code = _code(buildScript);
  final variables = {
    for (final match in _variable.allMatches(code)) match[1]!: match[2]!,
  };
  final resolved = code.replaceAllMapped(
    _variableInString,
    (name) => variables[name[1]] ?? name[0]!,
  );
  return {
    for (final match in _openInOneString.allMatches(resolved)) match[1]!,
    for (final match in _openInArguments.allMatches(resolved))
      '${match[1]}:${match[2]}:${match[3]}',
  };
}

/// A request answered with one version; an open answer settles nothing.
final _pinned = RegExp(r'"([^"\s]+)"\s*->\s*useVersion\("\d[\w.\-]*"\)');

/// The requests android/build.gradle.kts answers itself, each as
/// `group:artifact:version`.
Set<String> pinnedVersions(String buildScript) => {
  for (final match in _pinned.allMatches(_code(buildScript))) match[1]!,
};

/// The Gradle build scripts of the app and of every package it resolves, by
/// who asks.
Iterable<(String, File)> _buildScripts() sync* {
  yield ('the app', File(p.join('android', 'app', 'build.gradle.kts')));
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
      openVersions(r'''
        api("androidx.test:runner:1.2+")
        implementation 'com.example:any:+'
        implementation "com.example:latest:latest.release"
        implementation("com.example:range:[1.0,2.0)")
        implementation("com.example:fixed:1.2.0")
        // api("com.example:comment:1+")
        /* api("com.example:block-comment:1+") */
        maven { url = "https://example.com/maven" }
        include "**/*.jar"
        implementation "com.example:between-patterns:1.2+"
        exclude "**/build"
      '''),
      {
        'androidx.test:runner:1.2+',
        'com.example:any:+',
        'com.example:latest:latest.release',
        'com.example:range:[1.0,2.0)',
        'com.example:between-patterns:1.2+',
      },
    );
  });

  test('finds an open version in every notation Gradle takes', () {
    expect(
      openVersions(r'''
        implementation group: 'com.example', name: 'map', version: '1.+'
        implementation(group = "com.example", name = "named", version = "1.+")
        implementation 'com.example:archive:1.+@aar'
        implementation 'com.example:classifier:1.+:debug'
        def groovyVersion = '1.+'
        implementation "com.example:groovy-variable:$groovyVersion"
        ext.extraVersion = '1.+'
        implementation "com.example:extra:${rootProject.ext.extraVersion}"
        val kotlinVersion = "1.2.0"
        implementation("com.example:fixed-variable:$kotlinVersion")
        implementation group: 'com.example', name: 'fixed', version: '1.0'
      '''),
      {
        'com.example:map:1.+',
        'com.example:named:1.+',
        'com.example:archive:1.+',
        'com.example:classifier:1.+',
        'com.example:groovy-variable:1.+',
        'com.example:extra:1.+',
      },
    );
  });

  test('counts a pin only when it is in effect and names one version', () {
    expect(
      pinnedVersions(r'''
        "androidx.test:runner:1.2+" -> useVersion("1.3.0")
        "com.example:beta:1.+" -> useVersion("2.0.0-beta01")
        "com.example:prefix:1.+" -> useVersion("1.2+")
        "com.example:latest:1.+" -> useVersion("latest.release")
        "com.example:range:1.+" -> useVersion("[1.0,2.0)")
        // "com.example:comment:1.+" -> useVersion("1.0.0")
        /*
        "com.example:block-comment:1.+" -> useVersion("1.0.0")
        */
        val media3 = "1.9.2" // "com.example:end:1.+" -> useVersion("1.0.0")
      '''),
      {'androidx.test:runner:1.2+', 'com.example:beta:1.+'},
    );
  });

  test('a pin does not cover another open version of the same library', () {
    expect(
      openVersions('api("androidx.test:runner:1.7+")').difference(
        pinnedVersions('"androidx.test:runner:1.2+" -> useVersion("1.3.0")'),
      ),
      {'androidx.test:runner:1.7+'},
    );
  });

  test('android/build.gradle.kts pins every version left open', () {
    final pinned = pinnedVersions(
      File(p.join('android', 'build.gradle.kts')).readAsStringSync(),
    );
    final scripts = _buildScripts().toList();
    expect(
      scripts.map((script) => script.$1),
      contains('integration_test'),
      reason: 'the plugins were not found, so nothing would be checked',
    );

    final unpinned = [
      for (final (name, file) in scripts)
        for (final request in openVersions(file.readAsStringSync()))
          if (!pinned.contains(request)) '$request, asked for by $name',
    ];

    expect(
      unpinned,
      isEmpty,
      reason:
          'Gradle looks an open version up again every day, which fails the '
          'Android build when Maven Central is busy. Pin the version it comes '
          'to today in android/build.gradle.kts; '
          '"gradlew :<plugin>:dependencies" shows it.',
    );
  });
}
