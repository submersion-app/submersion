import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// Every instructor of a course survives a UDDF export and import (issue
/// #5728), and a file with only the single instructor still imports one.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final at = DateTime(2026);

  CourseInstructor entry(
    String id,
    String name,
    CourseInstructorRole role, {
    String? number,
    String? buddyId,
  }) => CourseInstructor(
    id: id,
    courseId: '',
    name: name,
    number: number,
    buddyId: buddyId,
    role: role,
    createdAt: at,
    updatedAt: at,
  );

  Future<String> export() async {
    final diverId = await createTestDiver();
    final anna = await BuddyRepository().createBuddy(
      Buddy(
        id: 'anna',
        diverId: diverId,
        name: 'Anna Lee',
        createdAt: at,
        updatedAt: at,
      ),
    );
    await CourseRepository().createCourse(
      Course(
        id: 'deep',
        diverId: diverId,
        name: 'Deep',
        agency: 'padi',
        startDate: DateTime(2026, 10, 11),
        instructors: [
          entry(
            'a',
            'Anna Lee',
            CourseInstructorRole.instructor,
            number: '123',
            buddyId: anna.id,
          ),
          entry('s', 'Sam Okafor', CourseInstructorRole.assistantInstructor),
        ],
        createdAt: at,
        updatedAt: at,
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      courses: await CourseRepository().getAllCourses(),
      buddies: await BuddyRepository().getAllBuddies(),
    );
  }

  Future<Course> restore(String xml) async {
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
    return (await CourseRepository().getAllCourses()).single;
  }

  test('the export keeps the single instructor and adds the list', () async {
    final xml = await export();
    expect(xml, contains('<instructorname>Anna Lee</instructorname>'));
    expect(xml, contains('<instructornumber>123</instructornumber>'));
    expect(xml, contains('<instructors>'));
    expect(xml, contains('<instructor role="assistantInstructor">'));
    expect(xml, contains('<name>Sam Okafor</name>'));
  });

  test('every instructor round-trips with role, number and buddy', () async {
    final course = await restore(await export());
    expect(course.instructors.map((e) => e.name), ['Anna Lee', 'Sam Okafor']);
    expect(course.instructors.map((e) => e.role), [
      CourseInstructorRole.instructor,
      CourseInstructorRole.assistantInstructor,
    ]);
    expect(course.instructors.first.number, '123');
    expect(course.instructors.last.number, isNull);
    final buddies = await BuddyRepository().getAllBuddies();
    expect(course.instructors.first.buddyId, buddies.single.id);
    expect(course.instructors.last.buddyId, isNull);
  });

  test('a file with only the single instructor imports one', () async {
    final xml = (await export()).replaceAll(
      RegExp(r'<instructors>.*?</instructors>', dotAll: true),
      '',
    );
    expect(xml, isNot(contains('<instructors>')));
    final course = await restore(xml);
    expect(course.instructors, hasLength(1));
    expect(course.instructors.single.name, 'Anna Lee');
    expect(course.instructors.single.number, '123');
    expect(course.instructors.single.role, CourseInstructorRole.instructor);
    expect(course.instructors.single.buddyId, isNotNull);
  });
}
