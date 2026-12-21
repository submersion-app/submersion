import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A course's cost and currency survive a UDDF export and import
/// (issue #5912).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> export(List<(String, double?, String?)> courses) async {
    final diverId = await createTestDiver();
    for (final (name, cost, currency) in courses) {
      await CourseRepository().createCourse(
        Course(
          id: '',
          diverId: diverId,
          name: name,
          agency: 'padi',
          startDate: DateTime(2026, 3, 3),
          cost: cost,
          costCurrency: currency,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
    }
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      courses: await CourseRepository().getAllCourses(),
    );
  }

  Future<Map<String, Course>> restore(String xml) async {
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
    return {
      for (final c in await CourseRepository().getAllCourses()) c.name: c,
    };
  }

  test('a cost and its currency round-trip', () async {
    final restored = await restore(await export([('Rescue', 450.5, 'EUR')]));
    expect(restored['Rescue']!.cost, 450.5);
    expect(restored['Rescue']!.costCurrency, 'EUR');
  });

  test('a cost with no currency comes back with none', () async {
    final restored = await restore(await export([('Rescue', 99, null)]));
    expect(restored['Rescue']!.cost, 99);
    expect(restored['Rescue']!.costCurrency, isNull);
  });

  test('a course with no cost writes no cost and imports none', () async {
    final xml = await export([('Rescue', null, null)]);
    expect(xml, isNot(contains('<cost>')));
    final restored = await restore(xml);
    expect(restored['Rescue']!.cost, isNull);
    expect(restored['Rescue']!.costCurrency, isNull);
  });

  // double.tryParse reads these, and JSON (sync, agent reads) cannot carry
  // a non-finite double, so a file holding one imports no cost.
  for (final text in ['NaN', 'Infinity', '-Infinity']) {
    test('a cost of $text imports as none', () {
      final course = XmlDocument.parse(
        '<course><name>Rescue</name><cost>$text</cost></course>',
      ).rootElement;
      expect(UddfImportParsers.parseCourse(course)['cost'], isNull);
    });
  }

  // The editor and the agent refuse a cost below zero, so a file holding
  // one imports no cost rather than one the Details card would reject.
  test('a negative cost imports as none', () {
    final course = XmlDocument.parse(
      '<course><name>Rescue</name><cost>-20</cost></course>',
    ).rootElement;
    expect(UddfImportParsers.parseCourse(course)['cost'], isNull);
  });

  test('a cost of zero imports as zero', () {
    final course = XmlDocument.parse(
      '<course><name>Rescue</name><cost>0</cost></course>',
    ).rootElement;
    expect(UddfImportParsers.parseCourse(course)['cost'], 0);
  });
}
