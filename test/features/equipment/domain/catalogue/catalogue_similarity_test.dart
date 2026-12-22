import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_similarity.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';

EquipmentCatalogueRecord _rec(
  String id,
  String maker,
  Map<String, Object> attributes, {
  EquipmentType type = EquipmentType.light,
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  model: id,
  type: type,
  attributes: attributes,
);

EquipmentCatalogue _catalogue(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: records,
      ),
    );

List<String> _ids(List<EquipmentCatalogueRecord> records) =>
    records.map((r) => r.id).toList();

void main() {
  final target = _rec('target', 'Bigblue', {'lumens': 1200});

  test('leaves out the record itself and other types', () {
    final other = _rec('suit', 'Bigblue', {
      'lumens': 1200,
    }, type: EquipmentType.videoLight);
    final near = _rec('near', 'Mares', {'lumens': 1100});
    final c = _catalogue([target, other, near]);
    expect(_ids(similarCatalogueRecords(c, target)), ['near']);
  });

  test('leaves out a record that shares no key', () {
    final bare = _rec('bare', 'Mares', const {});
    final burn = _rec('burn', 'Mares', {'burn_time_h': 2});
    final c = _catalogue([target, bare, burn]);
    expect(similarCatalogueRecords(c, target), isEmpty);
  });

  test('ranks closer figures first', () {
    final far = _rec('far', 'Mares', {'lumens': 500});
    final close = _rec('close', 'Mares', {'lumens': 1000});
    final c = _catalogue([target, far, close]);
    expect(_ids(similarCatalogueRecords(c, target)), ['close', 'far']);
  });

  test('prefers the same maker on equal distance', () {
    final other = _rec('a-other', 'Mares', {'lumens': 1000});
    final same = _rec('z-same', 'Bigblue', {'lumens': 1000});
    final c = _catalogue([target, other, same]);
    expect(_ids(similarCatalogueRecords(c, target)), ['z-same', 'a-other']);
  });

  test('averages over shared keys, a choice mismatch counting 1', () {
    final t = _rec('t', 'X', {'lumens': 1000, 'beam_type': 'spot'});
    final sameBeam = _rec('same-beam', 'Y', {
      'lumens': 500,
      'beam_type': 'spot',
    });
    final otherBeam = _rec('other-beam', 'Y', {
      'lumens': 1000,
      'beam_type': 'wide',
    });
    final c = _catalogue([t, sameBeam, otherBeam]);
    // same-beam: (0.5 + 0) / 2 = 0.25; other-beam: (0 + 1) / 2 = 0.5.
    expect(_ids(similarCatalogueRecords(c, t)), ['same-beam', 'other-beam']);
  });

  test('reads a thickness by its leading figure', () {
    final suit = _rec('suit', 'X', {
      'thickness_mm': '7/5',
    }, type: EquipmentType.wetsuit);
    final seven = _rec('seven', 'Y', {
      'thickness_mm': '7',
    }, type: EquipmentType.wetsuit);
    final three = _rec('three', 'Y', {
      'thickness_mm': '3',
    }, type: EquipmentType.wetsuit);
    final c = _catalogue([suit, three, seven]);
    expect(_ids(similarCatalogueRecords(c, suit)), ['seven', 'three']);
  });

  test('several close specs beat one exact one (final review)', () {
    final t = _rec('t', 'X', {
      'lumens': 1300,
      'burn_time_h': 2,
      'depth_rating_m': 150,
    });
    // Shares only the depth rating, exactly.
    final one = _rec('a-one', 'Y', {'depth_rating_m': 150});
    // Shares all three, each a little off.
    final close = _rec('z-close', 'Y', {
      'lumens': 1250,
      'burn_time_h': 2,
      'depth_rating_m': 100,
    });
    final c = _catalogue([t, one, close]);
    expect(_ids(similarCatalogueRecords(c, t)), ['z-close', 'a-one']);
  });

  test('equal distance from other makers goes by name', () {
    final z = _rec('z-name', 'Zulu', {'lumens': 1000});
    final a = _rec('a-name', 'Alpha', {'lumens': 1000});
    final c = _catalogue([target, z, a]);
    expect(_ids(similarCatalogueRecords(c, target)), ['a-name', 'z-name']);
  });

  test('two zeros are equal', () {
    final t = _rec('t', 'X', {'lumens': 0});
    final z = _rec('z', 'Y', {'lumens': 0});
    final c = _catalogue([t, z]);
    expect(_ids(similarCatalogueRecords(c, t)), ['z']);
  });

  test('stops at the limit', () {
    final records = [
      target,
      for (var i = 0; i < 8; i++) _rec('r$i', 'Mares', {'lumens': 1000 + i}),
    ];
    final c = _catalogue(records);
    expect(similarCatalogueRecords(c, target).length, 5);
    expect(similarCatalogueRecords(c, target, limit: 2).length, 2);
  });
}
