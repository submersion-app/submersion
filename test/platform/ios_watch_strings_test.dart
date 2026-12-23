import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'plist_test_helpers.dart';

/// The watch app's strings (issue #637). It is the first native code in the
/// repo to be translated, and none of the ARB guards read a string catalog,
/// so these check that every string the watch shows exists in all twelve
/// of the app's languages.

final _watchDir = p.join('ios', 'SubmersionWatch');
final _strings = p.join(_watchDir, 'App', 'Strings.swift');
final _project = p.join('ios', 'Runner.xcodeproj', 'project.pbxproj');

/// The app's languages, as a string catalog names them.
const _locales = [
  'ar',
  'de',
  'en',
  'es',
  'fr',
  'he',
  'hu',
  'it',
  'ja',
  'nl',
  'pt',
  'zh-Hans',
];

Map<String, Map<String, String>> _catalog(String name) {
  final decoded =
      jsonDecode(File(p.join(_watchDir, name)).readAsStringSync())
          as Map<String, Object?>;
  expect(decoded['sourceLanguage'], 'en', reason: name);
  final strings = decoded['strings']! as Map<String, Object?>;
  return {
    for (final MapEntry(:key, :value) in strings.entries)
      key: {
        for (final MapEntry(key: locale, value: entry)
            in ((value! as Map)['localizations'] as Map? ?? const {}).entries)
          if ((entry as Map)['stringUnit'] case {
            'state': 'translated',
            'value': final String text,
          })
            locale as String: text,
      },
  };
}

/// The keys the app asks for: every `String(localized: "...")` literal.
Set<String> _keysInCode() => {
  for (final match in RegExp(
    r'localized:\s*"((?:[^"\\]|\\.)*)"',
  ).allMatches(File(_strings).readAsStringSync()))
    match.group(1)!.replaceAll(r'\"', '"'),
};

List<String> _placeholders(String text) => [
  for (final match in RegExp(r'%(?:lld|@|%)').allMatches(text)) match.group(0)!,
]..sort();

void main() {
  for (final name in ['Localizable.xcstrings', 'InfoPlist.xcstrings']) {
    group(name, () {
      test('has every string in all twelve languages', () {
        final catalog = _catalog(name);
        expect(catalog, isNotEmpty);
        for (final MapEntry(:key, value: translations) in catalog.entries) {
          for (final locale in _locales) {
            expect(
              translations[locale]?.trim(),
              isNotEmpty,
              reason: '"$key" has no $locale translation',
            );
          }
        }
      });

      test('keeps each placeholder in every translation', () {
        for (final MapEntry(:key, value: translations) in _catalog(
          name,
        ).entries) {
          final wanted = _placeholders(translations['en']!);
          for (final MapEntry(key: locale, value: text)
              in translations.entries) {
            expect(_placeholders(text), wanted, reason: '"$key" in $locale');
          }
        }
      });

      test('uses no long dash', () {
        final dashes = RegExp('[${String.fromCharCodes([0x2013, 0x2014])}]');
        for (final MapEntry(:key, value: translations) in _catalog(
          name,
        ).entries) {
          for (final MapEntry(key: locale, value: text)
              in translations.entries) {
            expect(text, isNot(matches(dashes)), reason: '"$key" in $locale');
          }
        }
      });
    });
  }

  test('the catalog holds exactly the strings the app asks for', () {
    final inCode = _keysInCode();
    final inCatalog = _catalog('Localizable.xcstrings').keys.toSet();
    expect(inCode, isNotEmpty);
    expect(
      inCode.difference(inCatalog),
      isEmpty,
      reason: 'used in Strings.swift with no translation',
    );
    expect(
      inCatalog.difference(inCode),
      isEmpty,
      reason: 'translated but no longer used',
    );
  });

  test('the English text of each string is its key', () {
    for (final MapEntry(:key, value: translations) in _catalog(
      'Localizable.xcstrings',
    ).entries) {
      expect(translations['en'], key);
    }
  });

  test('every permission text in Info.plist is translated', () {
    final plist = XmlDocument.parse(
      File(p.join(_watchDir, 'Info.plist')).readAsStringSync(),
    ).rootElement.getElement('dict')!;
    final usageKeys = [
      for (final element in plist.childElements)
        if (element.name.local == 'key' &&
            element.innerText.endsWith('UsageDescription'))
          element.innerText,
    ];
    expect(usageKeys, isNotEmpty);
    final catalog = _catalog('InfoPlist.xcstrings');
    for (final key in usageKeys) {
      expect(catalog.keys, contains(key));
      expect(
        catalog[key]!['en'],
        dictValue(plist, key)!.innerText,
        reason: '$key: the English text in the catalog is the plist text',
      );
    }
    expect(catalog.keys.toSet(), usageKeys.toSet());
  });

  test('both catalogs are bundled, and the project knows the languages', () {
    final project = File(_project).readAsStringSync();
    for (final name in ['Localizable.xcstrings', 'InfoPlist.xcstrings']) {
      expect(project, contains('/* $name in Resources */'));
    }
    final regions = RegExp(
      r'knownRegions = \((.*?)\);',
      dotAll: true,
    ).firstMatch(project)!.group(1)!;
    for (final locale in _locales) {
      expect(
        regions,
        matches(
          RegExp('(^|[\\s"])${RegExp.escape(locale)}[",]', multiLine: true),
        ),
        reason: '$locale is not a known region of the project',
      );
    }
  });
}
