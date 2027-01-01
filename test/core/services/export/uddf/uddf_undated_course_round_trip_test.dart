import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// An intentionally undated course survives a Submersion UDDF backup and
/// restore without becoming dated today (issue #5677).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final completed = DateTime(2023, 4, 18);
  final planned = Course(
    id: 'planned-course',
    diverId: 'diver-round-trip',
    name: 'Rescue Diver',
    agency: 'padi',
    completionDate: completed,
    notes: 'Finished before the date was recorded',
    createdAt: completed,
    updatedAt: completed,
  );

  Future<String> export() => UddfFullExportService().generateAllDataXmlForTest(
    dives: const [],
    courses: [planned],
  );

  Future<Course> restore(String xml) async {
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    return (await CourseRepository().getAllCourses(diverId: diverId)).single;
  }

  test('the export marks a course with no start date', () async {
    final xml = await export();

    expect(xml, contains('<datesnotset>true</datesnotset>'));
    expect(xml, isNot(contains('<startdate>')));
  });

  test('a completed undated course stays undated after restore', () async {
    final restored = await restore(await export());

    expect(restored.startDate, isNull);
    expect(restored.completionDate, completed);
    expect(restored.name, 'Rescue Diver');
  });

  // One export from before the course was dated and one from after, imported
  // together: the batch folds them into one course with both the marker and
  // the date, whichever file comes first.
  for (final datedFirst in [true, false]) {
    test('a course dated in one of two merged exports keeps its start, '
        '${datedFirst ? 'dated' : 'undated'} file first', () async {
      final start = DateTime(2027, 3, 3);
      Future<Map<String, dynamic>> parsedCourse(DateTime? startDate) async {
        final xml = await UddfFullExportService().generateAllDataXmlForTest(
          dives: const [],
          courses: [
            Course(
              id: 'rescue',
              diverId: 'diver-round-trip',
              name: 'Rescue Diver',
              agency: 'padi',
              startDate: startDate,
              createdAt: completed,
              updatedAt: completed,
            ),
          ],
        );
        return (await ExportService().importAllDataFromUddf(
          xml,
        )).courses.single;
      }

      final files = [await parsedCourse(start), await parsedCourse(null)];
      final merged = const PayloadMerger().merge([
        for (final (i, course) in (datedFirst ? files : files.reversed).indexed)
          FilePayload(
            fileId: 'f$i',
            fileName: '$i.uddf',
            payload: ImportPayload(
              entities: {
                ImportEntityType.courses: [course],
              },
            ),
          ),
      ]);
      final data = UddfImportResult(
        courses: merged.entitiesOf(ImportEntityType.courses),
      );
      final diverId = await createTestDiver();
      await UddfEntityImporter().import(
        data: data,
        selections: UddfImportSelections.selectAll(data),
        repositories: buildRepositories(),
        diverId: diverId,
      );

      final restored = await CourseRepository().getAllCourses(diverId: diverId);
      expect(restored.single.startDate, start);
    });
  }
}
