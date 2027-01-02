import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

import 'plist_test_helpers.dart';

/// iOS shows the Health permission prompts itself, from the Runner target's
/// `InfoPlist.xcstrings`, and falls back to the English in `Info.plist`
/// without a word when a language is missing. So the files are checked here.
void main() {
  const keys = [
    'NSHealthShareUsageDescription',
    'NSHealthUpdateUsageDescription',
  ];

  String read(List<String> parts) =>
      File(p.joinAll(parts)).readAsStringSync().replaceAll('\r\n', '\n');

  final strings =
      (jsonDecode(read(['ios', 'Runner', 'InfoPlist.xcstrings']))
              as Map<String, dynamic>)['strings']
          as Map<String, dynamic>;

  String? text(String key, String language) {
    final entry = strings[key] as Map<String, dynamic>?;
    final localized = (entry?['localizations'] as Map?)?[language] as Map?;
    return (localized?['stringUnit'] as Map?)?['value'] as String?;
  }

  test('each Health prompt is translated for every app language', () {
    for (final key in keys) {
      final english = text(key, 'en');
      for (final locale in AppLocalizations.supportedLocales) {
        final code = locale.languageCode;
        if (code == 'en') continue;
        final translated = text(key, code == 'zh' ? 'zh-Hans' : code);
        expect(translated, isNotNull, reason: '$key has no $code');
        expect(translated, isNotEmpty, reason: '$key is empty in $code');
        expect(translated, isNot(english), reason: '$key is English in $code');
      }
    }
  });

  test('the English prompts are the ones in Info.plist', () {
    final plist = p.join('ios', 'Runner', 'Info.plist');
    for (final key in keys) {
      final inPlist = plistValue(plist, key)?.innerText;
      expect(text(key, 'en'), inPlist, reason: key);
    }
  });

  test('the app target ships the translated prompts', () {
    final project = read(['ios', 'Runner.xcodeproj', 'project.pbxproj']);
    final resources = RegExp(
      r'isa = PBXResourcesBuildPhase;.*?\};',
      dotAll: true,
    ).allMatches(project).map((match) => match[0]!);
    final runner = resources.singleWhere(
      (phase) => phase.contains('Main.storyboard in Resources'),
    );

    expect(runner, contains('InfoPlist.xcstrings in Resources'));
  });
}
