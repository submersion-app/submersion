import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certification_agencies/presentation/widgets/certification_agency_dropdown.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_card_editors.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/editing/course_card_editors.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_fields.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Each course card editor sets only its own card's values, with the edit
/// form's widgets and rules (issue #4527, phase 3).
void main() {
  Course course({
    DateTime? start,
    DateTime? completion,
    double? cost,
    String? costCurrency,
  }) => Course(
    id: 'k1',
    diverId: 'd',
    name: 'Rescue',
    agency: 'padi',
    startDate: start ?? DateTime(2026, 3, 1),
    completionDate: completion,
    location: 'Reef',
    cost: cost,
    costCurrency: costCurrency,
    notes: 'Calm',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> pumpEditor(
    WidgetTester tester,
    Widget editor, {
    DateTime? today,
    Size size = const Size(600, 1200),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          if (today != null) courseTodayProvider.overrideWithValue(today),
        ],
        child: Scaffold(body: SingleChildScrollView(child: editor)),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Enters a date through the picker's text input and confirms it.
  Future<void> enterDateInPicker(WidgetTester tester, DateTime date) async {
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    await tester.enterText(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      ),
      '$month/$day/${date.year}',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('Status sets only Status', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseStatusCardEditor(session: session));

    await tester.enterText(
      find.byKey(const ValueKey('course-edit-name')),
      'Advanced',
    );
    await tester.pump();

    expect(session.changedCardIds, {'status'});
    expect(session.working.name, 'Advanced');
  });

  testWidgets('Mark completed sets the completion date on Details, and the '
      'state reads Completed', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseStatusCardEditor(session: session));
    expect(find.text('In Progress'), findsOneWidget);

    await tester.tap(find.text('Mark as Completed'));
    await tester.pumpAndSettle();

    // No question: Cancel takes it back.
    expect(find.byType(AlertDialog), findsNothing);
    expect(session.working.completionDate, isNotNull);
    expect(session.changedCardIds, {'details'});
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Mark as Completed'), findsNothing);
  });

  // Both cards read the one shared day, never the clock of their own build,
  // so they cannot disagree across midnight.
  testWidgets('the Status and Details cards of a course still to come both '
      'read Upcoming', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(
      tester,
      Column(
        children: [
          CourseStatusCardEditor(session: session),
          CourseDetailsCardEditor(session: session),
        ],
      ),
      today: DateTime(2026, 2, 26, 20),
    );

    expect(find.text('Upcoming'), findsNWidgets(2));
    expect(find.text('Starts in 3 days'), findsOneWidget);
    expect(find.text('Course is in progress'), findsNothing);
  });

  testWidgets('Details sets only Details', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    await tester.enterText(
      find.byKey(const ValueKey('course-edit-location')),
      'Blue Hole',
    );
    await tester.pump();

    expect(session.changedCardIds, {'details'});
    expect(session.working.location, 'Blue Hole');
  });

  testWidgets('switching completed on shows today\'s date', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();

    final completed = session.working.completionDate!;
    final today = DateTime.now();
    expect(
      DateTime(completed.year, completed.month, completed.day),
      DateTime(today.year, today.month, today.day),
    );
    expect(find.text('Completion Date'), findsOneWidget);
  });

  testWidgets('Notes sets only Notes', (tester) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseNotesCardEditor(session: session));

    await tester.enterText(find.byType(TextField), 'Pool day');
    await tester.pump();

    expect(session.changedCardIds, {'notes'});
    expect(session.working.notes, 'Pool day');
  });

  testWidgets('the Details editor uses the shared agency picker', (
    tester,
  ) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    // The shared field opens the searchable picker over every agency
    // (issue #1648); agency_picker_filter_test pins what it lists.
    expect(find.byType(CertificationAgencyDropdown), findsOneWidget);
  });

  testWidgets('the course and certification Details editors offer the same '
      'agencies', (tester) async {
    final courseSession = EditSession(course());
    addTearDown(courseSession.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: courseSession));
    expect(find.byType(CertificationAgencyDropdown), findsOneWidget);

    final certSession = EditSession(
      Certification(
        id: 'c1',
        name: '',
        agency: 'padi',
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(certSession.dispose);
    await pumpEditor(
      tester,
      CertificationDetailsCardEditor(session: certSession),
    );

    expect(find.byType(CertificationAgencyDropdown), findsOneWidget);
  });

  testWidgets('the start date can be set more than one year ahead', (
    tester,
  ) async {
    final session = EditSession(course());
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    final target = DateTime(DateTime.now().year + 2, 6, 15);
    await tester.tap(find.text('Start Date'));
    await tester.pumpAndSettle();
    await enterDateInPicker(tester, target);

    expect(find.byType(DatePickerDialog), findsNothing);
    expect(session.working.startDate, target);
  });

  testWidgets('the completion date picker opens when the start date is in '
      'the future', (tester) async {
    final session = EditSession(
      course(start: DateTime(DateTime.now().year + 2, 6, 15)),
    );
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completion Date'));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  group('a course not dated yet (#5677)', () {
    Course undated({DateTime? completion}) => Course(
      id: 'k1',
      diverId: 'd',
      name: 'Rescue',
      agency: 'padi',
      completionDate: completion,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    Future<DateTime?> openedOn(WidgetTester tester, Course course) async {
      final session = EditSession(course);
      addTearDown(session.dispose);
      await pumpEditor(
        tester,
        CourseDetailsCardEditor(session: session),
        today: DateTime(2026, 2, 26, 20),
      );
      await tester.tap(find.text('Start Date'));
      await tester.pumpAndSettle();
      return tester
          .widget<DatePickerDialog>(find.byType(DatePickerDialog))
          .initialDate;
    }

    testWidgets('its start picker opens on today', (tester) async {
      expect(await openedOn(tester, undated()), DateTime(2026, 2, 26));
    });

    testWidgets('its start picker opens on the completion date when there is '
        'one', (tester) async {
      expect(
        await openedOn(tester, undated(completion: DateTime(2023, 7, 4))),
        DateTime(2023, 7, 4),
      );
    });

    testWidgets('its completion picker allows dates back to 1950', (
      tester,
    ) async {
      final session = EditSession(undated(completion: DateTime(2026, 2, 26)));
      addTearDown(session.dispose);
      await pumpEditor(
        tester,
        CourseDetailsCardEditor(session: session),
        today: DateTime(2026, 2, 26),
      );

      await tester.tap(find.text('Completion Date'));
      await tester.pumpAndSettle();

      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.firstDate, DateTime(1950));
    });

    testWidgets('the Completed switch does not call it in progress', (
      tester,
    ) async {
      final session = EditSession(undated());
      addTearDown(session.dispose);
      await pumpEditor(tester, CourseDetailsCardEditor(session: session));

      expect(find.text('Not Dated Yet'), findsOneWidget);
      expect(find.text('Course is in progress'), findsNothing);
    });

    testWidgets('the button that clears the start date says so', (
      tester,
    ) async {
      final session = EditSession(course());
      addTearDown(session.dispose);
      await pumpEditor(tester, CourseDetailsCardEditor(session: session));

      await tester.tap(find.byTooltip('Clear dates'));
      await tester.pumpAndSettle();

      expect(session.working.startDate, isNull);
      expect(find.byTooltip('Clear dates'), findsNothing);
      expect(find.text('Dates not set'), findsOneWidget);
    });
  });

  testWidgets('a start after the completion date pulls it along', (
    tester,
  ) async {
    final year = DateTime.now().year;
    final session = EditSession(
      course(start: DateTime(year, 1, 1), completion: DateTime(year, 1, 5)),
    );
    addTearDown(session.dispose);
    await pumpEditor(tester, CourseDetailsCardEditor(session: session));

    await tester.tap(find.text('Start Date'));
    await tester.pumpAndSettle();
    await enterDateInPicker(tester, DateTime(year, 2, 1));

    expect(session.working.completionDate, DateTime(year, 2, 1));
  });

  group('Details cost (#5912)', () {
    final l = AppLocalizationsEn();
    final costField = find.byKey(const ValueKey('course-edit-cost'));

    Future<EditSession<Course>> pumpDetails(
      WidgetTester tester, {
      double? cost,
      String? costCurrency,
      Size size = const Size(600, 1200),
    }) async {
      final session = EditSession(
        course(cost: cost, costCurrency: costCurrency),
      );
      addTearDown(session.dispose);
      await pumpEditor(
        tester,
        CourseDetailsCardEditor(session: session),
        size: size,
      );
      return session;
    }

    testWidgets('typing a cost sets it on Details', (tester) async {
      final session = await pumpDetails(tester);
      await tester.enterText(costField, '450.5');
      await tester.pump();
      expect(session.valueOf(courseCostField), 450.5);
      expect(session.changedCardIds, {'details'});
    });

    testWidgets('reads a comma decimal', (tester) async {
      final session = await pumpDetails(tester);
      await tester.enterText(costField, '450,5');
      await tester.pump();
      expect(session.valueOf(courseCostField), 450.5);
    });

    testWidgets('a stored cost shows, and clearing it stores none', (
      tester,
    ) async {
      final session = await pumpDetails(tester, cost: 450.5);
      expect(find.widgetWithText(TextField, '450.5'), findsOneWidget);
      await tester.enterText(costField, '');
      await tester.pump();
      expect(session.valueOf(courseCostField), isNull);
    });

    testWidgets('negative or unreadable text shows an error and keeps the '
        'last value', (tester) async {
      final session = await pumpDetails(tester, cost: 10);
      await tester.enterText(costField, '-20');
      await tester.pump();
      expect(find.text(l.numberInput_notNegative), findsOneWidget);
      expect(session.valueOf(courseCostField), 10);

      await tester.enterText(costField, '1.2.3');
      await tester.pump();
      expect(find.text(l.numberInput_invalidNumber('.')), findsOneWidget);
      expect(session.valueOf(courseCostField), 10);
    });

    testWidgets('the error is read whole at phone width', (tester) async {
      await pumpDetails(tester, size: const Size(400, 1200));
      await tester.enterText(costField, '1.2.3');
      await tester.pump();
      final error = tester.renderObject<RenderParagraph>(
        find.text(l.numberInput_invalidNumber('.')),
      );
      expect(error.didExceedMaxLines, isFalse);
    });

    testWidgets('no currency shows the default one, as the default', (
      tester,
    ) async {
      await pumpDetails(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('course-edit-cost-currency')),
          matching: find.text(l.courses_field_costCurrencyDefault('USD')),
        ),
        findsOneWidget,
      );
    });

    testWidgets('picking the default clears a chosen currency', (tester) async {
      final session = await pumpDetails(tester, costCurrency: 'GBP');
      await tester.tap(find.byKey(const ValueKey('course-edit-cost-currency')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('currency-picker-inherit')));
      await tester.pumpAndSettle();
      expect(session.valueOf(courseCostCurrencyField), isNull);
    });

    testWidgets('a stored currency shows, and picking one sets it', (
      tester,
    ) async {
      final session = await pumpDetails(tester, costCurrency: 'GBP');
      final currency = find.byKey(const ValueKey('course-edit-cost-currency'));
      expect(
        find.descendant(of: currency, matching: find.text('GBP')),
        findsOneWidget,
      );
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('currency-picker-EUR')));
      await tester.pumpAndSettle();
      expect(session.valueOf(courseCostCurrencyField), 'EUR');
    });
  });
}
