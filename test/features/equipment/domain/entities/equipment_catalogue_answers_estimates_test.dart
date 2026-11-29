import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';

/// An estimated weight or buoyancy is remembered in the item's catalogue
/// answers with the model it came from and the figure (issue #5145).
void main() {
  test('an estimate round-trips through the stored text', () {
    final answers = EquipmentCatalogueAnswers.empty.withEstimate(
      'dry_weight_kg',
      'apeks-xtx50',
      1.1,
    );
    final text = answers.encode()!;
    expect(jsonDecode(text), {
      'est': {
        'dry_weight_kg': {'from': 'apeks-xtx50', 'v': 1.1},
      },
    });
    expect(EquipmentCatalogueAnswers.decode(text), answers);
  });

  test('an estimate is the mark only while the value still matches', () {
    final answers = EquipmentCatalogueAnswers.empty.withEstimate(
      'buoyancy_kg',
      'xs-scuba-highland',
      -0.4,
    );
    expect(answers.estimateFor('buoyancy_kg', -0.4)?.from, 'xs-scuba-highland');
    expect(answers.estimateFor('buoyancy_kg', -0.5), isNull);
    expect(answers.estimateFor('buoyancy_kg', null), isNull);
    expect(answers.estimateFor('dry_weight_kg', -0.4), isNull);
  });

  test('removing an estimate leaves the other answers', () {
    final answers = EquipmentCatalogueAnswers.empty
        .withNotSame('mares-x')
        .withEstimate('dry_weight_kg', 'apeks-xtx50', 1.1)
        .withoutEstimate('dry_weight_kg');
    expect(answers.estimates, isEmpty);
    expect(answers.notSame, {'mares-x'});
  });

  test('an estimate alone is something to remember', () {
    final answers = EquipmentCatalogueAnswers.empty.withEstimate(
      'dry_weight_kg',
      'apeks-xtx50',
      1.1,
    );
    expect(answers.isEmpty, isFalse);
    expect(answers.withoutEstimate('dry_weight_kg').encode(), isNull);
  });

  test('a malformed estimate entry is skipped, the rest kept', () {
    final answers = EquipmentCatalogueAnswers.decode(
      jsonEncode({
        'not': ['mares-x'],
        'est': {
          'dry_weight_kg': {'from': 'apeks-xtx50', 'v': 1.1},
          'buoyancy_kg': {'from': 3, 'v': 'heavy'},
          'oops': 'text',
        },
      }),
    );
    expect(answers.notSame, {'mares-x'});
    expect(answers.estimates.keys, ['dry_weight_kg']);
    expect(answers.unknown, isEmpty);
  });
}
