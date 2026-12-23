import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A course's cost and currency (issue #5912) survive every repository
/// write and read: the table reads and the raw-row search.
void main() {
  late CourseRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = CourseRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('d1'),
            name: const Value('Diver'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  domain.Course course({double? cost, String? costCurrency}) => domain.Course(
    id: 'k1',
    diverId: 'd1',
    name: 'Rescue',
    agency: 'padi',
    startDate: DateTime(2026, 3, 3),
    location: 'Reef',
    cost: cost,
    costCurrency: costCurrency,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('create and read back the cost', () async {
    await repository.createCourse(course(cost: 450.5, costCurrency: 'EUR'));
    final read = await repository.getCourseById('k1');
    expect(read!.cost, 450.5);
    expect(read.costCurrency, 'EUR');
  });

  test('a course with no cost reads null', () async {
    await repository.createCourse(course());
    final read = await repository.getCourseById('k1');
    expect(read!.cost, isNull);
    expect(read.costCurrency, isNull);
  });

  test('update clears the cost', () async {
    await repository.createCourse(course(cost: 450.5, costCurrency: 'EUR'));
    await repository.updateCourse(course());
    final read = await repository.getCourseById('k1');
    expect(read!.cost, isNull);
    expect(read.costCurrency, isNull);
  });

  test('update sets the cost', () async {
    await repository.createCourse(course());
    await repository.updateCourse(course(cost: 120, costCurrency: 'GBP'));
    final read = await repository.getCourseById('k1');
    expect(read!.cost, 120);
    expect(read.costCurrency, 'GBP');
  });

  test('search reads the cost, a whole number as a double', () async {
    await repository.createCourse(course(cost: 450, costCurrency: 'EUR'));
    // SQLite hands a whole REAL back as an int to a raw select.
    await db.customStatement("UPDATE courses SET cost = 450 WHERE id = 'k1'");
    final found = await repository.searchCourses('Rescue');
    expect(found.single.cost, 450.0);
    expect(found.single.cost, isA<double>());
    expect(found.single.costCurrency, 'EUR');
  });
}
