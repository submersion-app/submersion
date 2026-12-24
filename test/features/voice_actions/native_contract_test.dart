import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/voice_actions/domain/voice_question.dart';
import 'package:submersion/features/voice_actions/presentation/services/last_dive_link_dispatcher.dart';
import 'package:submersion/features/voice_actions/voice_entry_point.dart';

/// Swift and Kotlin repeat a few names from the Dart code, and no compiler
/// sees both sides. A mismatch would only show as an assistant that never
/// answers.
void main() {
  String read(List<String> path) => File(p.joinAll(path)).readAsStringSync();

  void expectSharedNames(String source) {
    for (final question in VoiceQuestion.values) {
      expect(source, contains('"${question.wireName}"'));
    }
    expect(source, contains('"${voiceActionsChannel.name}"'));
    expect(source, contains('"voiceActionMain"'));
    expect(
      source,
      contains(
        '"package:submersion/features/voice_actions/voice_entry_point.dart"',
      ),
    );
    expect(source, contains('"$lastDiveLink"'));
  }

  // Dart's own 10 seconds and one for closing start only once the engine runs.
  test('both phones leave time for the engine to start', () {
    final swift = read(['ios', 'Runner', 'VoiceActionRunner.swift']);
    final kotlin = read([
      ...['android', 'app', 'src', 'main', 'kotlin', 'app', 'submersion'],
      'VoiceActionRunner.kt',
    ]);
    expect(swift, contains('timeout: TimeInterval = 20,'));
    expect(kotlin, contains('TIMEOUT_MS = 20_000L'));
  });

  group('iOS', () {
    String swift(String name) => read(['ios', 'Runner', '$name.swift']);
    Map<String, Map<String, dynamic>> catalog(String name) {
      final json =
          jsonDecode(read(['ios', 'Runner', '$name.xcstrings']))
              as Map<String, dynamic>;
      return {
        for (final MapEntry(:key, :value)
            in (json['strings'] as Map<String, dynamic>).entries)
          key:
              (value as Map<String, dynamic>)['localizations']
                  as Map<String, dynamic>,
      };
    }

    String? value(Map<String, dynamic> localizations, String language) =>
        ((localizations[language] as Map?)?['stringUnit'] as Map?)?['value']
            as String?;

    // Siri does not speak Hungarian. Its titles are still translated, for the
    // Shortcuts app.
    const siri = {
      'ar', 'de', 'en', 'es', 'fr', 'he', 'it', 'ja', 'nl', 'pt', 'zh-Hans', //
    };

    test('uses the Dart names', () {
      expectSharedNames(
        swift('VoiceActionRunner') + swift('VoiceActionIntents'),
      );
    });

    /// The phrases Siri listens for in [language], by their English words.
    Map<String, String> phrasesIn(String language) => {
      for (final match
          in RegExp(r'^"([^"]+)" = "([^"]+)";$', multiLine: true).allMatches(
            read(['ios', 'Runner', '$language.lproj', 'AppShortcuts.strings']),
          ))
        match[1]!: match[2]!,
    };

    // A plugin's static state is shared with the open app's engine, and would
    // be left pointing at an engine that is gone.
    test('starts with the plugins that reading needs, not all of them', () {
      final runner = swift('VoiceActionRunner');
      expect(runner, isNot(contains('GeneratedPluginRegistrant')));
      expect(runner, contains('SharedPreferencesPlugin.register('));
      expect(runner, contains('FlutterSecureStorageDarwinPlugin.register('));
    });

    test('every phrase is translated and names the app', () {
      final phrases = RegExp(r'"([^"\n]* \\\(\.applicationName\))"')
          .allMatches(swift('VoiceActionIntents'))
          .map(
            (m) =>
                m[1]!.replaceAll(r'\(.applicationName)', r'${applicationName}'),
          )
          .toSet();
      expect(phrases, hasLength(6));
      for (final language in siri) {
        final translated = phrasesIn(language);
        expect(translated.keys.toSet(), phrases, reason: language);
        for (final phrase in translated.values) {
          expect(phrase, contains(r'${applicationName}'), reason: language);
        }
        // Two actions cannot listen for the same words.
        expect(translated.values.toSet(), hasLength(6), reason: language);
      }
    });

    test('every title and message is translated', () {
      final texts =
          RegExp(
                r'(?:LocalizedStringResource = |LocalizedStringResource \{\s*|IntentDescription\(|shortTitle: )"([^"]+)"',
              )
              .allMatches(
                swift('VoiceActionRunner') + swift('VoiceActionIntents'),
              )
              .map((m) => m[1]!)
              .toSet();
      expect(texts, hasLength(7));
      final translated = catalog('Localizable');
      expect(translated.keys.toSet(), texts);
      for (final MapEntry(key: text, value: localizations)
          in translated.entries) {
        expect(localizations.keys.toSet(), {...siri, 'hu'}, reason: text);
        for (final language in localizations.keys) {
          expect(value(localizations, language), isNotEmpty);
        }
      }
    });

    test('the project lists every language', () {
      final project = read(['ios', 'Runner.xcodeproj', 'project.pbxproj']);
      final regions = RegExp(
        r'knownRegions = \(([^)]*)\)',
      ).firstMatch(project)![1]!;
      for (final language in {...siri, 'hu'}) {
        expect(regions, matches(RegExp('\\b"?$language"?,')));
      }
      for (final language in siri) {
        expect(
          project,
          matches(RegExp('path = "?$language\\.lproj/AppShortcuts\\.strings')),
        );
      }
    });
  });

  group('Android', () {
    List<String> main(List<String> path) => [
      'android',
      'app',
      'src',
      'main',
      ...path,
    ];
    String kotlin(String name) =>
        read(main(['kotlin', 'app', 'submersion', '$name.kt']));
    final service = kotlin('VoiceAppFunctionService');
    final functions = RegExp(
      '<appfunction>(.*?)</appfunction>',
      dotAll: true,
    ).allMatches(read(main(['assets', 'voice_app_functions.xml']))).toList();

    test('uses the Dart names', () {
      final runner = kotlin('VoiceActionRunner');
      expectSharedNames(service + runner);
      expect(runner, contains('DEVICE_LOCKED = "$deviceLockedArgument"'));
    });

    test('starts with the plugins that reading needs, not all of them', () {
      final runner = kotlin('VoiceActionRunner');
      // The last argument is automaticallyRegisterPlugins.
      expect(runner, contains('FlutterEngine(context, null, false)'));
      for (final plugin in [
        'SharedPreferencesPlugin()',
        'FlutterSecureStoragePlugin()',
        'JniPlugin()',
        'JniFlutterPlugin()',
      ]) {
        expect(runner, contains('.add($plugin)'));
      }
    });

    test('describes each function the service handles', () {
      final described = <String>{};
      for (final match in functions) {
        final function = match[1]!;
        String? tag(String name) =>
            RegExp('<$name>([^<]+)</$name>').firstMatch(function)?[1];
        final id = tag('id')!;
        described.add(id);
        // Android 16 reads the first form, later versions the second.
        expect(tag('function_id'), id);
        expect(tag('enabled_by_default'), 'true');
        expect(tag('enabledByDefault'), 'true');
        expect(tag('description'), isNotNull);
      }
      final handled = RegExp(
        r'^\s+"(\w+)" -> ',
        multiLine: true,
      ).allMatches(service).map((m) => m[1]!).toSet();
      expect(described, hasLength(3));
      expect(handled, described);
    });

    test('is on from Android 16 only', () {
      expect(
        read(main(['AndroidManifest.xml'])),
        contains('android:enabled="@bool/voice_app_functions_enabled"'),
      );
      String switchIn(String folder) =>
          read(main(['res', folder, 'voice_actions.xml']));
      expect(switchIn('values'), contains('>false</bool>'));
      expect(switchIn('values-v36'), contains('>true</bool>'));
    });
  });
}
