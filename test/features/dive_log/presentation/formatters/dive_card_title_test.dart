import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_card_title.dart';

void main() {
  group('namedDiveTitle', () {
    test('a named dive under the site title slot shows name over site', () {
      expect(
        namedDiveTitle(
          titleField: DiveField.siteName,
          effectiveName: 'Deep Dive #3',
          siteName: 'San Francisco Wall',
        ),
        const NamedDiveTitle(name: 'Deep Dive #3', site: 'San Francisco Wall'),
      );
    });

    test('the Dive Name title slot gains the same site line', () {
      expect(
        namedDiveTitle(
          titleField: DiveField.diveName,
          effectiveName: 'Deep Dive #3',
          siteName: 'San Francisco Wall',
        ),
        const NamedDiveTitle(name: 'Deep Dive #3', site: 'San Francisco Wall'),
      );
    });

    test('an unnamed dive keeps today\'s card', () {
      expect(
        namedDiveTitle(
          titleField: DiveField.siteName,
          effectiveName: null,
          siteName: 'San Francisco Wall',
        ),
        isNull,
      );
    });

    test('any other title field keeps today\'s card', () {
      expect(
        namedDiveTitle(
          titleField: DiveField.diveTypeName,
          effectiveName: 'Deep Dive #3',
          siteName: 'San Francisco Wall',
        ),
        isNull,
      );
    });

    test('a missing or blank site gives no site line', () {
      for (final site in [null, '', '   ']) {
        expect(
          namedDiveTitle(
            titleField: DiveField.siteName,
            effectiveName: 'Deep Dive #3',
            siteName: site,
          ),
          const NamedDiveTitle(name: 'Deep Dive #3'),
          reason: 'site: "$site"',
        );
      }
    });

    test('the site is trimmed', () {
      expect(
        namedDiveTitle(
          titleField: DiveField.siteName,
          effectiveName: 'Deep Dive #3',
          siteName: '  Reef ',
        )?.site,
        'Reef',
      );
    });
  });
}
