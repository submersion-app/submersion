import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/equipment_detail_section_columns.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';

/// Where each gear card sits on a wide page, and when the page is wide
/// (issue #6209).
void main() {
  test('rail membership is the eight compact cards', () {
    final rail = {
      for (final id in EquipmentDetailSectionId.values)
        if (id.column == EquipmentDetailColumn.rail) id,
    };
    expect(rail, {
      EquipmentDetailSectionId.serviceClocks,
      EquipmentDetailSectionId.location,
      EquipmentDetailSectionId.passport,
      EquipmentDetailSectionId.manufacturer,
      EquipmentDetailSectionId.firmware,
      EquipmentDetailSectionId.transmitter,
      EquipmentDetailSectionId.exposure,
      EquipmentDetailSectionId.twinSet,
    });
  });

  test('only a rail card that always draws opens the rail', () {
    final opens = {
      for (final id in EquipmentDetailSectionId.values)
        if (id.opensRail) id,
    };
    expect(opens, {
      EquipmentDetailSectionId.serviceClocks,
      EquipmentDetailSectionId.location,
      EquipmentDetailSectionId.passport,
      EquipmentDetailSectionId.firmware,
      EquipmentDetailSectionId.exposure,
    });
  });

  test('the cards that always draw something', () {
    final always = {
      for (final id in EquipmentDetailSectionId.values)
        if (id.alwaysDraws) id,
    };
    expect(always, {
      // Main column.
      EquipmentDetailSectionId.details,
      EquipmentDetailSectionId.photos,
      EquipmentDetailSectionId.divePhotos,
      EquipmentDetailSectionId.observations,
      EquipmentDetailSectionId.components,
      EquipmentDetailSectionId.unitConfigurations,
      EquipmentDetailSectionId.serviceHistory,
      // Rail.
      EquipmentDetailSectionId.serviceClocks,
      EquipmentDetailSectionId.location,
      EquipmentDetailSectionId.passport,
      EquipmentDetailSectionId.firmware,
      EquipmentDetailSectionId.exposure,
    });
  });

  group('equipmentDetailRailWidth', () {
    test('there is no rail below 760', () {
      expect(equipmentDetailRailWidth(759), isNull);
      expect(equipmentDetailRailWidth(390), isNull);
    });

    test('the rail is 36% of the width, held between 320 and 380', () {
      expect(equipmentDetailRailWidth(760), 320);
      expect(equipmentDetailRailWidth(770), 320);
      expect(equipmentDetailRailWidth(1000), 360);
      expect(equipmentDetailRailWidth(1058), 380);
      expect(equipmentDetailRailWidth(2000), 380);
    });
  });

  group('splitEquipmentDetailSections', () {
    test('keeps the saved order in each column', () {
      // Notes can draw nothing, and rides in the column Details holds open.
      final split = splitEquipmentDetailSections(const [
        EquipmentDetailSectionId.location,
        EquipmentDetailSectionId.details,
        EquipmentDetailSectionId.exposure,
        EquipmentDetailSectionId.notes,
      ]);
      expect(split.main, const [
        EquipmentDetailSectionId.details,
        EquipmentDetailSectionId.notes,
      ]);
      expect(split.rail, const [
        EquipmentDetailSectionId.location,
        EquipmentDetailSectionId.exposure,
      ]);
    });

    test('self-hiding rail cards alone open no rail', () {
      const shown = [
        EquipmentDetailSectionId.details,
        EquipmentDetailSectionId.manufacturer,
        EquipmentDetailSectionId.twinSet,
        EquipmentDetailSectionId.transmitter,
      ];
      final split = splitEquipmentDetailSections(shown);
      expect(split.main, shown);
      expect(split.rail, isEmpty);
    });

    test('with nothing for the main column there is no rail', () {
      const shown = [
        EquipmentDetailSectionId.location,
        EquipmentDetailSectionId.serviceClocks,
      ];
      final split = splitEquipmentDetailSections(shown);
      expect(split.main, shown);
      expect(split.rail, isEmpty);
    });

    test('a main column of cards that can draw nothing gets no rail', () {
      const shown = [
        EquipmentDetailSectionId.notes,
        EquipmentDetailSectionId.condition,
        EquipmentDetailSectionId.linkedFiles,
        EquipmentDetailSectionId.location,
        EquipmentDetailSectionId.serviceClocks,
      ];
      final split = splitEquipmentDetailSections(shown);
      expect(split.main, shown);
      expect(split.rail, isEmpty);
    });

    test('a self-hiding card rides in a rail another card opened', () {
      final split = splitEquipmentDetailSections(const [
        EquipmentDetailSectionId.manufacturer,
        EquipmentDetailSectionId.details,
        EquipmentDetailSectionId.location,
      ]);
      expect(split.main, const [EquipmentDetailSectionId.details]);
      expect(split.rail, const [
        EquipmentDetailSectionId.manufacturer,
        EquipmentDetailSectionId.location,
      ]);
    });
  });
}
