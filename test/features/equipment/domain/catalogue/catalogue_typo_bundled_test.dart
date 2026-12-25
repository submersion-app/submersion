import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/equipment/data/catalogue/equipment_catalogue_parser.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';

/// Gear the catalogue lacks must not be offered a sibling (issue #5770):
/// over the bundled catalogue, a model's own name must almost never be a
/// "typo" of another model of its maker.
void main() {
  test('a catalogue name is almost never close to a sibling', () {
    final file = parseEquipmentCatalogue(
      File(
        p.join('assets', 'data', 'equipment_catalogue.json'),
      ).readAsStringSync(),
    )!;
    final catalogue = EquipmentCatalogue(file);
    final confused = [
      for (final record in file.records)
        for (final other in catalogue.models(record.type, record.manufacturer))
          if (other.id != record.id &&
              catalogueModelTypoEdits(record.model, [
                    other.model,
                    ...other.aliases,
                  ]) !=
                  null)
            '${record.manufacturer}: ${record.model} / ${other.model}',
    ];
    expect(file.records, isNotEmpty);
    expect(
      confused.length,
      lessThan(file.records.length / 100),
      reason: confused.join('\n'),
    );
  });
}
