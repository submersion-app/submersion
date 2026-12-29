import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/constants/course_field.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';

final _customCatalog = CertificationCatalog(
  agencies: [
    CustomCertificationAgency(
      id: 'club-x',
      diverId: 'a',
      name: 'Club X',
      colorArgb: 0xFF3B82F6,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ],
  levels: [
    CustomCertificationLevel(
      id: 'ice-diver',
      diverId: 'a',
      agencyId: 'padi',
      name: 'Ice Diver',
      isProgression: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ],
);

void main() {
  // A UnitFormatter backed by metric default settings.
  const units = UnitFormatter(AppSettings());

  // A representative Course entity for adapter tests.
  final testCourse = Course(
    id: 'course-1',
    diverId: 'diver-1',
    name: 'Advanced Open Water',
    agency: CertificationAgency.padi.name,
    startDate: DateTime(2024, 3, 1),
    completionDate: DateTime(2024, 3, 5),
    instructorName: 'Jane Smith',
    instructorNumber: 'INST-789',
    // As a repository read carries it (issue #5728).
    instructors: [
      CourseInstructor(
        id: 'i1',
        courseId: 'course-1',
        name: 'Jane Smith',
        number: 'INST-789',
        createdAt: DateTime(2024, 3, 1),
        updatedAt: DateTime(2024, 3, 1),
      ),
    ],
    location: 'Gozo, Malta',
    notes: 'Completed all dives',
    createdAt: DateTime(2024, 3, 1),
    updatedAt: DateTime(2024, 3, 5),
  );

  final dateFormat = DateFormat.yMMMd();

  group('CourseFieldAdapter.allFields', () {
    test('has expected count matching CourseField.values', () {
      expect(
        CourseFieldAdapter.instance.allFields.length,
        equals(CourseField.values.length),
      );
    });

    test('contains all CourseField values', () {
      expect(
        CourseFieldAdapter.instance.allFields,
        containsAll(CourseField.values),
      );
    });
  });

  group('CourseFieldAdapter.fieldsByCategory', () {
    test('groups core fields together', () {
      final byCategory = CourseFieldAdapter.instance.fieldsByCategory;
      expect(
        byCategory['core'],
        containsAll([
          CourseField.courseName,
          CourseField.agency,
          CourseField.location,
          CourseField.isCompleted,
        ]),
      );
    });

    test('groups dates fields together', () {
      final byCategory = CourseFieldAdapter.instance.fieldsByCategory;
      expect(
        byCategory['dates'],
        containsAll([
          CourseField.startDate,
          CourseField.completionDate,
          CourseField.durationDays,
        ]),
      );
    });

    test('groups instructor fields together', () {
      final byCategory = CourseFieldAdapter.instance.fieldsByCategory;
      expect(
        byCategory['instructor'],
        containsAll([CourseField.instructorName, CourseField.instructorNumber]),
      );
    });

    test('groups other fields together', () {
      final byCategory = CourseFieldAdapter.instance.fieldsByCategory;
      expect(byCategory['other'], containsAll([CourseField.notes]));
    });

    test('covers all CourseField values across categories', () {
      final byCategory = CourseFieldAdapter.instance.fieldsByCategory;
      final allGrouped = byCategory.values.expand((v) => v).toList();
      expect(allGrouped.length, equals(CourseField.values.length));
    });
  });

  group('CourseFieldAdapter.extractValue', () {
    final adapter = CourseFieldAdapter.instance;

    test('returns course name', () {
      expect(
        adapter.extractValue(CourseField.courseName, testCourse),
        equals('Advanced Open Water'),
      );
    });

    test('returns agency enum', () {
      expect(
        adapter.extractValue(CourseField.agency, testCourse),
        equals(CertificationAgency.padi.name),
      );
    });

    test('returns startDate', () {
      expect(
        adapter.extractValue(CourseField.startDate, testCourse),
        equals(DateTime(2024, 3, 1)),
      );
    });

    test('returns completionDate', () {
      expect(
        adapter.extractValue(CourseField.completionDate, testCourse),
        equals(DateTime(2024, 3, 5)),
      );
    });

    test('returns durationDays counted inclusively over calendar days', () {
      // Mar 1 through Mar 5 inclusive = 5 training days (Mar 1, 2, 3, 4, 5).
      expect(
        adapter.extractValue(CourseField.durationDays, testCourse),
        equals(5),
      );
    });

    test('returns null durationDays when completionDate is null', () {
      final inProgress = testCourse.clearCompletionDate();
      expect(
        adapter.extractValue(CourseField.durationDays, inProgress),
        isNull,
      );
    });

    test('returns instructorName', () {
      expect(
        adapter.extractValue(CourseField.instructorName, testCourse),
        equals('Jane Smith'),
      );
    });

    test('joins every instructor name and number (#5728)', () {
      CourseInstructor e(String id, String name, [String? number]) =>
          CourseInstructor(
            id: id,
            courseId: 'course-1',
            name: name,
            number: number,
            createdAt: DateTime(2024),
            updatedAt: DateTime(2024),
          );
      final several = testCourse.copyWith(
        instructors: [e('a', 'Anna', '1'), e('m', 'Marco'), e('s', 'Sam', '3')],
      );
      expect(
        adapter.extractValue(CourseField.instructorName, several),
        'Anna, Marco, Sam',
      );
      expect(
        adapter.extractValue(CourseField.instructorNumber, several),
        '1, 3',
      );
    });

    test('returns instructorNumber', () {
      expect(
        adapter.extractValue(CourseField.instructorNumber, testCourse),
        equals('INST-789'),
      );
    });

    test('returns location', () {
      expect(
        adapter.extractValue(CourseField.location, testCourse),
        equals('Gozo, Malta'),
      );
    });

    test('returns isCompleted as true when completionDate set', () {
      expect(adapter.extractValue(CourseField.isCompleted, testCourse), isTrue);
    });

    test('returns isCompleted as false when completionDate is null', () {
      final inProgress = testCourse.clearCompletionDate();
      expect(
        adapter.extractValue(CourseField.isCompleted, inProgress),
        isFalse,
      );
    });

    test('returns Markdown notes as plain words', () {
      expect(
        adapter.extractValue(
          CourseField.notes,
          testCourse.copyWith(notes: '# Plan\n**Bring torch**'),
        ),
        'Plan\nBring torch',
      );
    });

    test('returns notes when non-empty', () {
      expect(
        adapter.extractValue(CourseField.notes, testCourse),
        equals('Completed all dives'),
      );
    });

    test('returns empty string for notes when empty', () {
      final emptyNotes = testCourse.copyWith(notes: '');
      expect(adapter.extractValue(CourseField.notes, emptyNotes), equals(''));
    });

    test('returns null for nullable fields when not set', () {
      final minimal = Course(
        id: 'min-1',
        diverId: 'diver-1',
        name: 'Basic',
        agency: CertificationAgency.ssi.name,
        startDate: DateTime(2024, 1, 1),
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      );
      expect(adapter.extractValue(CourseField.completionDate, minimal), isNull);
      expect(adapter.extractValue(CourseField.instructorName, minimal), isNull);
      expect(
        adapter.extractValue(CourseField.instructorNumber, minimal),
        isNull,
      );
      expect(adapter.extractValue(CourseField.location, minimal), isNull);
    });
  });

  group('CourseFieldAdapter.formatValue', () {
    final adapter = CourseFieldAdapter.instance;

    test('returns -- for null value', () {
      expect(
        adapter.formatValue(CourseField.courseName, null, units),
        equals('--'),
      );
    });

    test('formats agency as its display name (issue #690)', () {
      expect(
        adapter.formatValue(
          CourseField.agency,
          CertificationAgency.padi.name,
          units,
        ),
        equals('PADI'),
      );
    });

    test('formats startDate with DateFormat.yMMMd()', () {
      final dt = DateTime(2024, 3, 1);
      expect(
        adapter.formatValue(CourseField.startDate, dt, units),
        equals(dateFormat.format(dt)),
      );
    });

    test('formats completionDate with DateFormat.yMMMd()', () {
      final dt = DateTime(2024, 3, 5);
      expect(
        adapter.formatValue(CourseField.completionDate, dt, units),
        equals(dateFormat.format(dt)),
      );
    });

    test('formats durationDays as "X days"', () {
      expect(
        adapter.formatValue(CourseField.durationDays, 4, units),
        equals('4 days'),
      );
    });

    test('formats isCompleted true as "Yes"', () {
      expect(
        adapter.formatValue(CourseField.isCompleted, true, units),
        equals('Yes'),
      );
    });

    test('formats isCompleted false as "No"', () {
      expect(
        adapter.formatValue(CourseField.isCompleted, false, units),
        equals('No'),
      );
    });

    test('returns string values for text fields', () {
      expect(
        adapter.formatValue(
          CourseField.courseName,
          'Advanced Open Water',
          units,
        ),
        equals('Advanced Open Water'),
      );
    });

    test('returns string for instructorName', () {
      expect(
        adapter.formatValue(CourseField.instructorName, 'Jane Smith', units),
        equals('Jane Smith'),
      );
    });

    test('returns string for location', () {
      expect(
        adapter.formatValue(CourseField.location, 'Gozo, Malta', units),
        equals('Gozo, Malta'),
      );
    });

    test('returns -- for empty string in text fields', () {
      expect(adapter.formatValue(CourseField.notes, '', units), equals('--'));
    });

    test('returns -- for null durationDays', () {
      expect(
        adapter.formatValue(CourseField.durationDays, null, units),
        equals('--'),
      );
    });

    test('returns -- for null completionDate', () {
      expect(
        adapter.formatValue(CourseField.completionDate, null, units),
        equals('--'),
      );
    });
  });

  group('CourseFieldAdapter.fieldFromName', () {
    final adapter = CourseFieldAdapter.instance;

    test('resolves courseName', () {
      expect(
        adapter.fieldFromName('courseName'),
        equals(CourseField.courseName),
      );
    });

    test('resolves agency', () {
      expect(adapter.fieldFromName('agency'), equals(CourseField.agency));
    });

    test('resolves startDate', () {
      expect(adapter.fieldFromName('startDate'), equals(CourseField.startDate));
    });

    test('resolves completionDate', () {
      expect(
        adapter.fieldFromName('completionDate'),
        equals(CourseField.completionDate),
      );
    });

    test('resolves durationDays', () {
      expect(
        adapter.fieldFromName('durationDays'),
        equals(CourseField.durationDays),
      );
    });

    test('resolves instructorName', () {
      expect(
        adapter.fieldFromName('instructorName'),
        equals(CourseField.instructorName),
      );
    });

    test('resolves instructorNumber', () {
      expect(
        adapter.fieldFromName('instructorNumber'),
        equals(CourseField.instructorNumber),
      );
    });

    test('resolves location', () {
      expect(adapter.fieldFromName('location'), equals(CourseField.location));
    });

    test('resolves isCompleted', () {
      expect(
        adapter.fieldFromName('isCompleted'),
        equals(CourseField.isCompleted),
      );
    });

    test('resolves notes', () {
      expect(adapter.fieldFromName('notes'), equals(CourseField.notes));
    });

    test('throws for unknown field name', () {
      expect(() => adapter.fieldFromName('nonExistentField'), throwsStateError);
    });
  });

  group('CourseField EntityField properties', () {
    test('displayName is set for all fields', () {
      expect(CourseField.courseName.displayName, equals('Name'));
      expect(CourseField.agency.displayName, equals('Agency'));
      expect(CourseField.startDate.displayName, equals('Start Date'));
      expect(CourseField.completionDate.displayName, equals('Completion Date'));
      expect(CourseField.durationDays.displayName, equals('Duration'));
      expect(CourseField.instructorName.displayName, equals('Instructor Name'));
      expect(
        CourseField.instructorNumber.displayName,
        equals('Instructor Number'),
      );
      expect(CourseField.location.displayName, equals('Location'));
      expect(CourseField.cost.displayName, equals('Cost'));
      expect(CourseField.isCompleted.displayName, equals('Completed'));
      expect(CourseField.notes.displayName, equals('Notes'));
    });

    test('shortLabel is set for all fields', () {
      expect(CourseField.courseName.shortLabel, equals('Name'));
      expect(CourseField.agency.shortLabel, equals('Agency'));
      expect(CourseField.startDate.shortLabel, equals('Started'));
      expect(CourseField.completionDate.shortLabel, equals('Completed'));
      expect(CourseField.durationDays.shortLabel, equals('Duration'));
      expect(CourseField.instructorName.shortLabel, equals('Instructor'));
      expect(CourseField.instructorNumber.shortLabel, equals('Instr. #'));
      expect(CourseField.location.shortLabel, equals('Location'));
      expect(CourseField.cost.shortLabel, equals('Cost'));
      expect(CourseField.isCompleted.shortLabel, equals('Done'));
      expect(CourseField.notes.shortLabel, equals('Notes'));
    });

    test('icon is set for all fields', () {
      expect(CourseField.courseName.icon, equals(Icons.school));
      expect(CourseField.agency.icon, equals(Icons.business));
      expect(CourseField.startDate.icon, equals(Icons.play_arrow));
      expect(CourseField.completionDate.icon, equals(Icons.flag));
      expect(CourseField.durationDays.icon, equals(Icons.timer));
      expect(CourseField.instructorName.icon, equals(Icons.person));
      expect(CourseField.instructorNumber.icon, equals(Icons.badge));
      expect(CourseField.location.icon, equals(Icons.place));
      expect(CourseField.isCompleted.icon, equals(Icons.check_circle_outline));
      expect(CourseField.notes.icon, equals(Icons.notes));
    });

    test('defaultWidth is positive for all fields', () {
      for (final field in CourseField.values) {
        expect(field.defaultWidth, greaterThan(0), reason: field.name);
      }
    });

    test('specific defaultWidth values', () {
      expect(CourseField.courseName.defaultWidth, equals(150));
      expect(CourseField.agency.defaultWidth, equals(100));
      expect(CourseField.startDate.defaultWidth, equals(100));
      expect(CourseField.completionDate.defaultWidth, equals(100));
      expect(CourseField.durationDays.defaultWidth, equals(80));
      expect(CourseField.instructorName.defaultWidth, equals(120));
      expect(CourseField.instructorNumber.defaultWidth, equals(110));
      expect(CourseField.location.defaultWidth, equals(120));
      expect(CourseField.isCompleted.defaultWidth, equals(80));
      expect(CourseField.notes.defaultWidth, equals(150));
    });

    test('minWidth is positive and <= defaultWidth for all fields', () {
      for (final field in CourseField.values) {
        expect(field.minWidth, greaterThan(0), reason: field.name);
        expect(
          field.minWidth,
          lessThanOrEqualTo(field.defaultWidth),
          reason: field.name,
        );
      }
    });

    test('specific minWidth values', () {
      expect(CourseField.courseName.minWidth, equals(80));
      expect(CourseField.agency.minWidth, equals(60));
      expect(CourseField.startDate.minWidth, equals(70));
      expect(CourseField.completionDate.minWidth, equals(70));
      expect(CourseField.durationDays.minWidth, equals(60));
      expect(CourseField.instructorName.minWidth, equals(80));
      expect(CourseField.instructorNumber.minWidth, equals(70));
      expect(CourseField.location.minWidth, equals(70));
      expect(CourseField.isCompleted.minWidth, equals(50));
      expect(CourseField.notes.minWidth, equals(60));
    });

    test('sortable is correct for all fields', () {
      expect(CourseField.courseName.sortable, isTrue);
      expect(CourseField.agency.sortable, isTrue);
      expect(CourseField.startDate.sortable, isTrue);
      expect(CourseField.completionDate.sortable, isTrue);
      expect(CourseField.durationDays.sortable, isTrue);
      expect(CourseField.instructorName.sortable, isTrue);
      expect(CourseField.instructorNumber.sortable, isFalse);
      expect(CourseField.location.sortable, isTrue);
      expect(CourseField.isCompleted.sortable, isTrue);
      expect(CourseField.notes.sortable, isFalse);
    });

    test('categoryName is set for all fields', () {
      expect(CourseField.courseName.categoryName, equals('core'));
      expect(CourseField.agency.categoryName, equals('core'));
      expect(CourseField.location.categoryName, equals('core'));
      expect(CourseField.isCompleted.categoryName, equals('core'));
      expect(CourseField.startDate.categoryName, equals('dates'));
      expect(CourseField.completionDate.categoryName, equals('dates'));
      expect(CourseField.durationDays.categoryName, equals('dates'));
      expect(CourseField.instructorName.categoryName, equals('instructor'));
      expect(CourseField.instructorNumber.categoryName, equals('instructor'));
      expect(CourseField.notes.categoryName, equals('other'));
    });

    test('isRightAligned is only true for the numeric columns', () {
      const numeric = {CourseField.durationDays, CourseField.cost};
      for (final field in numeric) {
        expect(field.isRightAligned, isTrue, reason: field.name);
      }
      for (final field in CourseField.values) {
        if (!numeric.contains(field)) {
          expect(field.isRightAligned, isFalse, reason: field.name);
        }
      }
    });
  });

  test('formats custom agencies and levels by name (issue #690)', () {
    final adapter = CourseFieldAdapter.withCatalog(_customCatalog);
    const units = UnitFormatter(AppSettings());
    expect(adapter.formatValue(CourseField.agency, 'club-x', units), 'Club X');
    expect(adapter.formatValue(CourseField.agency, 'padi', units), 'PADI');
    // The shared instance knows built-ins only.
    expect(
      CourseFieldAdapter.instance.formatValue(
        CourseField.agency,
        'club-x',
        units,
      ),
      'Unknown agency',
    );
  });

  group('CourseField.cost (#5912)', () {
    final adapter = CourseFieldAdapter.instance;
    Course costed({double? cost, String? currency}) =>
        testCourse.copyWith(cost: cost, costCurrency: currency);

    test('extracts the cost with its currency', () {
      expect(
        adapter.extractValue(
          CourseField.cost,
          costed(cost: 450.5, currency: 'EUR'),
        ),
        const MoneyAmount(450.5, 'EUR'),
      );
    });

    test('no cost extracts null and formats as --', () {
      final value = adapter.extractValue(CourseField.cost, testCourse);
      expect(value, isNull);
      expect(adapter.formatValue(CourseField.cost, value, units), '--');
    });

    test('formats in its own currency', () {
      final value = adapter.extractValue(
        CourseField.cost,
        costed(cost: 450.5, currency: 'EUR'),
      );
      expect(
        adapter.formatValue(CourseField.cost, value, units),
        formatMoney(450.5, 'EUR'),
      );
    });

    test('no currency formats in the default currency', () {
      const euroUnits = UnitFormatter(AppSettings(defaultCurrency: 'EUR'));
      final value = adapter.extractValue(CourseField.cost, costed(cost: 99));
      expect(
        adapter.formatValue(CourseField.cost, value, euroUnits),
        formatMoney(99, 'EUR'),
      );
    });

    test('a bare number formats in the default currency', () {
      const euroUnits = UnitFormatter(AppSettings(defaultCurrency: 'EUR'));
      expect(
        adapter.formatValue(CourseField.cost, 99, euroUnits),
        formatMoney(99, 'EUR'),
      );
    });

    test('is a sortable, right-aligned core column', () {
      expect(CourseField.cost.sortable, isTrue);
      expect(CourseField.cost.isRightAligned, isTrue);
      expect(CourseField.cost.categoryName, 'core');
      expect(CourseField.cost.icon, Icons.payments_outlined);
    });
  });
}
