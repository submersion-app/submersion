import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A dive center's opening hours, fill hours and closed mark survive a UDDF
/// export and import (issue #4667).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final hours = OpeningHours(
    schedules: [
      OpeningSchedule(
        days: {
          DateTime.monday: DayHours.ranges(const [TimeRange(1020, 1200)]),
          DateTime.saturday: DayHours.ranges(const [
            TimeRange(600, 840),
            TimeRange(900, 1020),
          ]),
        },
      ),
    ],
    note: 'Trimix on Wednesdays',
  );

  Future<String> export(
    OpeningHours? hours, {
    bool closed = false,
    (int, int)? fill,
  }) async {
    final diverId = await createTestDiver();
    await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        diverId: diverId,
        name: 'Reef Divers',
        openingHours: hours,
        isPermanentlyClosed: closed,
        fillOpensAt: fill?.$1,
        fillClosesAt: fill?.$2,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      diveCenters: await DiveCenterRepository().getAllDiveCenters(),
    );
  }

  Future<DiveCenter> restore(String xml) async {
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    return (await DiveCenterRepository().getAllDiveCenters()).single;
  }

  test('opening hours round-trip', () async {
    expect((await restore(await export(hours))).openingHours, hours);
  });

  // Hours without the mark would make a shop that has shut read "Open now".
  test('a permanently closed center stays closed', () async {
    final restored = await restore(await export(hours, closed: true));
    expect(restored.isPermanentlyClosed, isTrue);
    expect(restored.openingHours, hours);
  });

  test('a center in business writes no closed mark', () async {
    final xml = await export(hours);
    expect(xml, isNot(contains('permanentlyclosed')));
    expect((await restore(xml)).isPermanentlyClosed, isFalse);
  });

  // Files imported together fold a center they share, a later one filling
  // only what an earlier one left out: silence must not read as "open".
  test('a closed mark in one of two files imported together is kept', () async {
    final older = await export(null);
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final newer = await export(hours, closed: true);

    final merged = const PayloadMerger().merge([
      for (final (i, xml) in [older, newer].indexed)
        FilePayload(
          fileId: 'f$i',
          fileName: '$i.uddf',
          payload: await UddfImportParser().parse(utf8.encode(xml)),
        ),
    ]);

    final center = merged.entitiesOf(ImportEntityType.diveCenters).single;
    expect(center['openingHours'], isNotNull);
    expect(center['isPermanentlyClosed'], isTrue);
  });

  test('fill hours round-trip beside the opening hours', () async {
    final restored = await restore(await export(hours, fill: (480, 1020)));
    expect(restored.fillOpensAt, 480);
    expect(restored.fillClosesAt, 1020);
    expect(restored.openingHours, hours);
  });

  // The Contact card refuses to save each of these.
  for (final (opens, closes) in [
    ('1020', '480'),
    ('480', '480'),
    ('480', '1440'),
    ('-5', '480'),
    ('480', 'noon'),
  ]) {
    test('fill hours $opens to $closes import as none', () {
      final center = UddfImportParsers.parseDiveCenter(
        XmlDocument.parse(
          '<center><name>Reef</name><fillopensat>$opens</fillopensat>'
          '<fillclosesat>$closes</fillclosesat></center>',
        ).rootElement,
      );
      expect(center['fillOpensAt'], isNull);
      expect(center['fillClosesAt'], isNull);
    });
  }

  test('a center with no hours writes none and imports none', () async {
    final xml = await export(null);
    expect(xml, isNot(contains('openinghours')));
    expect((await restore(xml)).openingHours, isNull);
  });

  test('hours that cannot be read import as none', () async {
    final xml = (await export(hours)).replaceFirst(
      RegExp('<openinghours>.*?</openinghours>', dotAll: true),
      '<openinghours>Mon to Fri</openinghours>',
    );
    expect(xml, contains('Mon to Fri'));
    expect((await restore(xml)).openingHours, isNull);
  });
}
