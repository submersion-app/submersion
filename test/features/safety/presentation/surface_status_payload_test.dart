import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/surface_status_payload.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final end = DateTime.fromMillisecondsSinceEpoch(1798053600000, isUtc: true);

  SurfaceStatus restricted(NoFlyCategory category, {int hours = 24}) =>
      SurfaceStatus(
        lastDiveEnd: end,
        noFly: NoFlyStatus(
          until: end.add(Duration(hours: hours)),
          category: category,
          interval: Duration(hours: hours),
        ),
      );

  String encode(
    SurfaceStatus status, {
    Locale locale = const Locale('en'),
    bool use24Hour = true,
  }) => surfaceStatusPayload(
    status,
    l10n: lookupAppLocalizations(locale),
    language: locale.languageCode,
    use24Hour: use24Hour,
  );

  Map<String, dynamic> decode(String payload) =>
      jsonDecode(payload) as Map<String, dynamic>;

  // The Swift side decodes exactly this; `SurfacePayloadTests.swift` holds the
  // same document.
  test('is the document the widget reads', () {
    expect(decode(encode(restricted(NoFlyCategory.deco))), {
      'version': 1,
      'lastDiveEnd': 1798053600000,
      'noFlyUntil': 1798140000000,
      'inWaterSince': null,
      'use24Hour': true,
      'language': 'en',
      'rightToLeft': false,
      'labels': {
        'surfaceInterval': 'Surface interval',
        'surfaceIntervalShort': 'SI',
        'noFly': 'No-fly',
        'since': 'Since {time}',
        'until': 'Until {time}',
        'guideline': '24 h guideline, decompression dive',
        'clear': 'No flying restriction',
        'noRecentDives': 'No recent dives',
        'inWater': 'Dive in progress',
        'didYouSurface': 'Did you surface? Open Submersion',
      },
    });
  });

  test('names the guideline in force', () {
    String guideline(NoFlyCategory category, int hours) =>
        (decode(encode(restricted(category, hours: hours)))['labels']
                as Map<String, dynamic>)['guideline']
            as String;

    expect(guideline(NoFlyCategory.single, 12), '12 h guideline, single dive');
    expect(
      guideline(NoFlyCategory.repetitive, 18),
      '18 h guideline, repetitive dives',
    );
  });

  test('has no guideline without a restriction', () {
    final json = decode(encode(SurfaceStatus(lastDiveEnd: end)));

    expect(json['noFlyUntil'], isNull);
    expect((json['labels'] as Map)['guideline'], isNull);
  });

  test('carries a dive in progress and the 12 h clock', () {
    final json = decode(
      encode(SurfaceStatus(inWaterSince: end), use24Hour: false),
    );

    expect(json['inWaterSince'], 1798053600000);
    expect(json['lastDiveEnd'], isNull);
    expect(json['use24Hour'], isFalse);
  });

  test('is the same text for the same status', () {
    expect(
      encode(restricted(NoFlyCategory.deco)),
      encode(restricted(NoFlyCategory.deco)),
    );
  });

  group('in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      test('$locale fills the time in later and stays under 4 KB', () {
        for (final category in NoFlyCategory.values) {
          final payload = encode(restricted(category), locale: locale);
          final json = decode(payload);
          final labels = json['labels'] as Map<String, dynamic>;

          expect(labels['since'], contains('{time}'));
          expect(labels['until'], contains('{time}'));
          expect(labels['guideline'], contains('24'));
          expect(
            json['rightToLeft'],
            const {'ar', 'he'}.contains(locale.languageCode),
          );
          // ActivityKit refuses more than 4 KB.
          expect(utf8.encode(payload).length, lessThan(4096));
        }
      });
    }
  });
}
