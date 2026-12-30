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
const _open = r'''(?:[^"'\s:@]*\+|latest\.\w+|[\[(\]][^"':@!]*)''';

/// A group or an artifact, which may hold a variable: "camera-${part}".
const _name = r'[\w.\-${}]+';

/// `"group:artifact:1.2+"`, also with a classifier, "@aar" or "!!" behind it.
final _openInOneString = RegExp(
  '''["']($_name:$_name:$_open)(?:(?:!!|[:@])[^"']*)?["']''',
);

/// `group: 'group', name: 'artifact', version: '1.2+'` in any order; Kotlin
/// has `=` there.
const _argument = r'''\b(?:group|name|version)\s*[:=]\s*["'][^"'\n]*["']''';
final _arguments = RegExp('$_argument\\s*,\\s*$_argument\\s*,\\s*$_argument');
final _argumentValue = RegExp(
  r'''(group|name|version)\s*[:=]\s*["']([^"'\n]*)["']''',
);

/// Kotlin's `("group", "artifact", "1.2+")`.
final _openInThreeStrings = RegExp(
  '''["']($_name)["']\\s*,\\s*["']($_name)["']\\s*,\\s*["']($_open)["']''',
);

/// An open version with no library beside it, as in `strictly("1.2+")`.
/// Narrower than [_open], since any string can stand alone.
final _openAlone = RegExp(
  r'''["'](\d[\w.\-]*\+|\$[\w.\-${}]*\.\+|latest\.\w+'''
  r'''|[\[(\]][\w.\-\s]*,[\w.\-\s]*[\[)\]])(?:!![^"']*)?["']''',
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
final _variable = RegExp(
  r'''\b(\w+)(?:\s*:\s*\w+)?\s*=\s*["']([^"'\n]*)["']''',
);
final _variableInString = RegExp(r'\$\{?(?:\w+\.)*(\w+)\}?');

/// A variable given as the version itself: behind `version:` or as the third
/// argument after two strings.
final _variableAsVersion = RegExp(
  r'''(?<=\bversion\s*[:=]\s*|["']\s*,\s*["'][^"'\n]*["']\s*,\s*)'''
  r'''(?:\w+\.)*(\w+)\b(?!\s*[.(:=])''',
);

/// [code] with the variables it declares written out.
String _inlined(String code) {
  final values = _values(code);
  return code
      .replaceAllMapped(_variableInString, (m) => values[m[1]] ?? m[0]!)
      .replaceAllMapped(_variableAsVersion, (m) {
        final value = values[m[1]];
        return value == null ? m[0]! : '"$value"';
      });
}

Map<String, String> _values(String code) => {
  for (final match in _variable.allMatches(code)) match[1]!: match[2]!,
};

/// The dependencies [buildScript] asks for in an open version, each as
/// `group:artifact:version`.
///
/// An open version that stands in a notation not read here, a `strictly(...)`
/// block for one, is returned without a library, so that it cannot go
/// unnoticed.
Set<String> openVersions(String buildScript) {
  final code = _code(buildScript);
  // Twice, for a variable made from another one.
  final resolved = _inlined(_inlined(code));
  final used = {
    for (final pattern in [_variableInString, _variableAsVersion])
      for (final match in pattern.allMatches(code)) match[1]!,
  };
  final values = _values(resolved);
  // The requests read below, and the variables behind them.
  final rest = resolved
      .replaceAll(_arguments, '')
      .replaceAll(_openInThreeStrings, '')
      .replaceAllMapped(
        _variable,
        (m) => used.contains(m[1]) && values[m[1]] == m[2] ? '' : m[0]!,
      );
  return {
    for (final match in _openInOneString.allMatches(resolved)) match[1]!,
    for (final match in _openInThreeStrings.allMatches(resolved))
      '${match[1]}:${match[2]}:${match[3]}',
    for (final match in _arguments.allMatches(resolved))
      ..._openInOneString
          .allMatches(_inOneString(match[0]!))
          .map((request) => request[1]!),
    for (final match in _openAlone.allMatches(rest)) match[1]!,
  };
}

/// `"group:name:version"` for the three named [arguments].
String _inOneString(String arguments) {
  final values = {
    for (final match in _argumentValue.allMatches(arguments))
      match[1]!: match[2]!,
  };
  return '"${values['group']}:${values['name']}:${values['version']}"';
}

/// A request answered with one version; an open answer settles nothing.
final _pinned = RegExp(r'"([^"\n]+)"\s*->\s*useVersion\("\d[\w.\-]*"\)');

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

  test('finds an open version in each common notation', () {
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

  test('finds an open version whatever the arguments look like', () {
    expect(
      openVersions(r'''
        implementation("com.example", "positional", "1.+")
        implementation name: 'reordered', group: 'com.example', version: '1.+'
        def groovyVersion = '1.+'
        implementation group: 'com.example', name: 'map', version: groovyVersion
        implementation("com.example", "variable", groovyVersion)
        implementation("com.example", "fixed", "1.0")
      '''),
      {
        'com.example:positional:1.+',
        'com.example:reordered:1.+',
        'com.example:map:1.+',
        'com.example:variable:1.+',
      },
    );
  });

  test('finds an open version however its variable is declared', () {
    expect(
      openVersions(r'''
        val typed: String = "1.+"
        implementation("com.example:typed:$typed")
        def major = '2'
        def nested = "$major.+"
        implementation "com.example:nested:$nested"
      '''),
      {'com.example:typed:1.+', 'com.example:nested:2.+'},
    );
  });

  test('keeps a library name that holds an unknown variable', () {
    expect(openVersions(r'api("androidx.camera:camera-${part}:1.+")'), {
      r'androidx.camera:camera-${part}:1.+',
    });
  });

  test('reports an open version it cannot tie to a library on its own', () {
    for (final script in [
      r'''api("com.example:a") { version { strictly("1.+") } }''',
      r'''extra["v"] = "1.+"; api("com.example:a:${extra["v"]}")''',
      r'''val v by extra("1.+"); api("com.example:a:$v")''',
      "def v = '1.+'; api 'com.example:a:' + v",
      "def v = '1.+'; api \"com.example:a:\$v\"\nv = '2.0'",
      // The first request explains only itself, not the second one.
      '''api("com.example", "b", "1.+"); a { version { prefer("1.+") } }''',
    ]) {
      expect(openVersions(script), contains('1.+'), reason: script);
    }
    expect(openVersions('a { version { require("[1.0, 2.0[") } }'), {
      '[1.0, 2.0[',
    });
    expect(openVersions('a { version { prefer("latest.release") } }'), {
      'latest.release',
    });
  });

  test('takes no other string for an open version', () {
    expect(
      openVersions(r'''
        version = "1.0-SNAPSHOT"
        def dashed = text.replaceAll("\\+", "-")
        println("[done]")
        implementation("com.example:strict:1.0!!")
      '''),
      isEmpty,
    );
  });

  test('reads the "!!" shorthand and a range with a space', () {
    expect(
      openVersions(r'''
        implementation("com.example:strict:1.+!!")
        implementation("com.example:preferred:[1.0,2.0)!!1.5")
        implementation("com.example:spaced:[1.0, 2.0)")
      '''),
      {
        'com.example:strict:1.+',
        'com.example:preferred:[1.0,2.0)',
        'com.example:spaced:[1.0, 2.0)',
      },
    );
    expect(
      pinnedVersions('"com.example:spaced:[1.0, 2.0)" -> useVersion("1.5")'),
      {'com.example:spaced:[1.0, 2.0)'},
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

  test('the pins reach the dependencies and the buildscript classpath', () {
    final script = _code(
      File(p.join('android', 'build.gradle.kts')).readAsStringSync(),
    );
    for (final container in ['configurations', 'buildscript.configurations']) {
      expect(
        script,
        matches(
          '(?<![\\w.])${RegExp.escape(container)}\\.all\\s*\\{'
          '[^}]*\\bpinOpenVersions\\(\\)',
        ),
        reason: '$container.all does not apply the pins',
      );
    }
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
          '"gradlew :<plugin>:dependencies" shows it. An entry that does not '
          'name its library in full uses a notation openVersions cannot '
          'read yet: teach it that one first.',
    );
  });
}
