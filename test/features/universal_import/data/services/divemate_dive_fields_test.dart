import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/services/divemate_dive_fields.dart';
import 'package:submersion/features/universal_import/data/services/divemate_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';

const _book = DivingLogLogbook(
  dives: [],
  capabilities: DivingLogCapabilities(tables: {}, columns: {}),
  placesById: {7: DivingLogRawPlace(id: 7, water: 1)},
);

void main() {
  group('applyToDive', () {
    test('a Diving Log dive is left alone', () {
      final dive = <String, dynamic>{'notes': 'n'};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(id: 1),
        _book,
      );
      expect(dive, {'notes': 'n'});
    });

    test('the site water stands in when the dive has none', () {
      final dive = <String, dynamic>{};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          placeId: 7,
          diveMate: DiveMateDiveExtras(water: 0),
        ),
        _book,
      );
      expect(dive['waterType'], 'salt');
    });

    test('text no field holds is appended to the notes', () {
      final dive = <String, dynamic>{'notes': 'great dive'};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          diveMate: DiveMateDiveExtras(
            visibility: 'trüb nach Sturm',
            current: 'Gegenströmung am Riff',
          ),
        ),
        _book,
      );
      expect(
        dive['notes'],
        'great dive\n\nVisibility: trüb nach Sturm\n'
        'Current: Gegenströmung am Riff',
      );
      expect(dive.containsKey('visibility'), isFalse);
      expect(dive.containsKey('currentStrength'), isFalse);
    });

    test('leftover text becomes the notes when there were none', () {
      final dive = <String, dynamic>{};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          diveMate: DiveMateDiveExtras(current: 'Gegenströmung'),
        ),
        _book,
      );
      expect(dive['notes'], 'Current: Gegenströmung');
    });

    test('the equipment weight, which no field holds, goes to the notes '
        '(#5944)', () {
      final dive = <String, dynamic>{'notes': 'great dive'};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          diveMate: DiveMateDiveExtras(equipmentWeightKg: 38.3),
        ),
        _book,
      );
      expect(dive['notes'], 'great dive\n\nEquipment weight: 38.3 kg');
    });

    test('a whole-kilogram equipment weight reads without decimals', () {
      final dive = <String, dynamic>{};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          diveMate: DiveMateDiveExtras(equipmentWeightKg: 5.0),
        ),
        _book,
      );
      expect(dive['notes'], 'Equipment weight: 5 kg');
    });

    test('no equipment weight leaves the notes alone', () {
      final dive = <String, dynamic>{'notes': 'n'};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          diveMate: DiveMateDiveExtras(equipmentWeightKg: 0),
        ),
        _book,
      );
      expect(dive['notes'], 'n');
    });

    test(
      'splits the serial DiveMate appends to the computer model (#5943)',
      () {
        final dive = <String, dynamic>{
          'diveComputerModel': 'Shearwater Perdix AI 1A2B3C4D',
        };
        DiveMateDiveFields.applyToDive(
          dive,
          const DivingLogRawDive(
            id: 1,
            computer: 'Shearwater Perdix AI 1A2B3C4D',
            diveMate: DiveMateDiveExtras(),
          ),
          _book,
        );
        expect(dive['diveComputerModel'], 'Shearwater Perdix AI');
        expect(dive['diveComputerSerial'], '1A2B3C4D');
      },
    );

    test('leaves a computer model without a serial as it is', () {
      final dive = <String, dynamic>{'diveComputerModel': 'Shearwater Perdix2'};
      DiveMateDiveFields.applyToDive(
        dive,
        const DivingLogRawDive(
          id: 1,
          computer: 'Shearwater Perdix2',
          diveMate: DiveMateDiveExtras(),
        ),
        _book,
      );
      expect(dive['diveComputerModel'], 'Shearwater Perdix2');
      expect(dive.containsKey('diveComputerSerial'), isFalse);
    });
  });

  group('applyToTanks', () {
    test('a tank without DiveMate extras is left alone', () {
      final tanks = [
        <String, dynamic>{'order': 0},
      ];
      DiveMateDiveFields.applyToTanks(tanks, const [
        DivingLogRawTank(tankId: 1),
      ]);
      expect(tanks.single, {'order': 0});
    });
  });
}
