import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';

void main() {
  final may = DateTime.utc(2026, 5, 1);
  final june = DateTime.utc(2026, 6, 1);

  test('seen round-trips through the stored text', () {
    final answers = EquipmentCatalogueAnswers.empty.withSeen('perdix', may, {
      'dryWeightKg': 0.25,
      'brand': 'Shearwater',
      'wirelessAir': 1.0,
    });
    final read = EquipmentCatalogueAnswers.decode(answers.encode());
    expect(read, answers);
    expect(
      read.seen['perdix'],
      CatalogueSeen(
        asOf: may,
        values: const {
          'dryWeightKg': 0.25,
          'brand': 'Shearwater',
          'wirelessAir': 1.0,
        },
      ),
    );
  });

  test('withSeen merges fields and keeps the later date', () {
    final answers = EquipmentCatalogueAnswers.empty
        .withSeen('perdix', june, {'brand': 'Shearwater', 'model': 'Perdix'})
        .withSeen('perdix', may, {'model': 'Perdix 2'});
    expect(answers.seen['perdix']!.asOf, june);
    expect(answers.seen['perdix']!.values, {
      'brand': 'Shearwater',
      'model': 'Perdix 2',
    });
  });

  test('withoutSeen drops the record', () {
    final answers = EquipmentCatalogueAnswers.empty
        .withSeen('perdix', may, {'brand': 'Shearwater'})
        .withSeen('teric', may, {'brand': 'Shearwater'})
        .withoutSeen('perdix');
    expect(answers.seen.keys, ['teric']);
  });

  test('a malformed seen entry is skipped, the rest kept', () {
    final stored = jsonEncode({
      'seen': {
        'bad-date': {
          'at': 'not a date',
          'v': {'brand': 'X'},
        },
        'no-values': {'at': '2026-05-01T00:00:00.000Z'},
        'good': {
          'at': '2026-05-01T00:00:00.000Z',
          'v': {'brand': 'Shearwater', 'odd': <String, Object>{}},
        },
      },
    });
    final read = EquipmentCatalogueAnswers.decode(stored);
    expect(read.seen.keys, ['good']);
    expect(read.seen['good']!.values, {'brand': 'Shearwater'});
  });

  test('seen keeps the encode stable', () {
    final a = EquipmentCatalogueAnswers.empty
        .withSeen('b', may, {'z': 1.0, 'a': 'x'})
        .withSeen('a', may, {'brand': 'B'});
    final b = EquipmentCatalogueAnswers.empty
        .withSeen('a', may, {'brand': 'B'})
        .withSeen('b', may, {'a': 'x', 'z': 1.0});
    expect(a.encode(), b.encode());
    expect(EquipmentCatalogueAnswers.decode(a.encode()).encode(), a.encode());
  });

  test('answers with only seen are not empty', () {
    final answers = EquipmentCatalogueAnswers.empty.withSeen('perdix', may, {
      'brand': 'Shearwater',
    });
    expect(answers.isEmpty, isFalse);
    expect(answers.encode(), isNotNull);
    expect(answers.seen.containsKey('perdix'), isTrue);
    expect(answers.withoutSeen('perdix').isEmpty, isTrue);
  });

  test('a later local date is kept in UTC', () {
    final local = DateTime.utc(2026, 7, 1).toLocal();
    final answers = EquipmentCatalogueAnswers.empty
        .withSeen('perdix', may, {'brand': 'A'})
        .withSeen('perdix', local, {'brand': 'B'});
    expect(answers.seen['perdix']!.asOf.isUtc, isTrue);
    expect(EquipmentCatalogueAnswers.decode(answers.encode()), answers);
  });
}
