import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';

void main() {
  final may = DateTime.utc(2026, 5, 1);
  final june = DateTime.utc(2026, 6, 1);

  test('seen round-trips through the stored text', () {
    final answers = SiteCatalogueAnswers.empty.withSeen('rec-1', may, {
      'depth': [5.0, 18.0],
      'country': 'Mexico',
      'difficulty': 'intermediate',
    });
    final read = SiteCatalogueAnswers.decode(answers.encode());
    expect(read, answers);
    expect(
      read.seen['rec-1'],
      CatalogueSeen(
        asOf: may,
        values: const {
          'depth': [5.0, 18.0],
          'country': 'Mexico',
          'difficulty': 'intermediate',
        },
      ),
    );
  });

  test('a depth with only a maximum round-trips', () {
    final answers = SiteCatalogueAnswers.empty.withSeen('rec-1', may, {
      'depth': [null, 30.0],
    });
    final read = SiteCatalogueAnswers.decode(answers.encode());
    expect(read.seen['rec-1']!.values['depth'], [null, 30.0]);
  });

  test('a list value round-trips sorted', () {
    final answers = SiteCatalogueAnswers.empty.withSeen('rec-1', may, {
      'siteTypes': ['wall', 'reef'],
    });
    final read = SiteCatalogueAnswers.decode(answers.encode());
    expect(read.seen['rec-1']!.values['siteTypes'], ['reef', 'wall']);
  });

  test('withSeen merges fields and keeps the later date', () {
    final answers = SiteCatalogueAnswers.empty
        .withSeen('rec-1', june, {'country': 'Mexico', 'region': 'QR'})
        .withSeen('rec-1', may, {'region': 'Quintana Roo'});
    expect(answers.seen['rec-1']!.asOf, june);
    expect(answers.seen['rec-1']!.values, {
      'country': 'Mexico',
      'region': 'Quintana Roo',
    });
  });

  test('withoutSeen drops the record', () {
    final answers = SiteCatalogueAnswers.empty
        .withSeen('a', may, {'country': 'X'})
        .withSeen('b', may, {'country': 'Y'})
        .withoutSeen('a');
    expect(answers.seen.keys, ['b']);
  });

  test('a malformed seen entry is skipped, the rest kept', () {
    final stored = jsonEncode({
      'seen': {
        'bad': {'at': 5, 'v': <String, Object>{}},
        'good': {
          'at': '2026-05-01T00:00:00.000Z',
          'v': {
            'country': 'Mexico',
            'odd': {'x': 1},
          },
        },
      },
    });
    final read = SiteCatalogueAnswers.decode(stored);
    expect(read.seen.keys, ['good']);
    expect(read.seen['good']!.values, {'country': 'Mexico'});
  });

  test('seen keeps the encode stable', () {
    final a = SiteCatalogueAnswers.empty
        .withSeen('b', may, {'z': 'x', 'a': 1.0})
        .withSeen('a', may, {'country': 'B'});
    final b = SiteCatalogueAnswers.empty
        .withSeen('a', may, {'country': 'B'})
        .withSeen('b', may, {'a': 1.0, 'z': 'x'});
    expect(a.encode(), b.encode());
    expect(SiteCatalogueAnswers.decode(a.encode()).encode(), a.encode());
  });

  test('answers with only seen are not empty', () {
    final answers = SiteCatalogueAnswers.empty.withSeen('rec-1', may, {
      'country': 'Mexico',
    });
    expect(answers.isEmpty, isFalse);
    expect(answers.encode(), isNotNull);
    expect(answers.withoutSeen('rec-1').isEmpty, isTrue);
  });
}
