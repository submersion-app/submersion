import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/checklists/domain/entities/checklist_template.dart';
import 'package:submersion/features/checklists/domain/services/checklist_rows.dart';

/// A template applied to a trip with no dates (issue #5287): each item keeps
/// its offset and has no due date until the trip is dated.
void main() {
  final at = DateTime(2026);
  var next = 0;
  String newId() => 'n${next++}';

  ChecklistTemplateItem templateItem(String title, {int? offset}) =>
      ChecklistTemplateItem(
        id: title,
        templateId: 'tp',
        title: title,
        dueOffsetDays: offset,
        createdAt: at,
        updatedAt: at,
      );

  ChecklistTemplateRows apply(DateTime? tripStart) => checklistRowsFromTemplate(
    templateItems: [
      templateItem('Book flights', offset: 60),
      templateItem('Pack'),
    ],
    templateSections: const [],
    checklistId: 'c1',
    tripStart: tripStart,
    existingItems: const [],
    existingSections: const [],
    newId: newId,
    now: at,
  );

  test('items applied to an undated trip keep their offset, no due date', () {
    final rows = apply(null);
    final flights = rows.items.first;
    expect(flights.dueDate, isNull);
    expect(flights.dueOffsetDays, 60);
    expect(rows.items.last.dueOffsetDays, isNull);
  });

  test('items applied to a dated trip keep their offset beside the date', () {
    final flights = apply(DateTime(2027, 3, 3)).items.first;
    expect(flights.dueDate, DateTime(2027, 1, 2));
    expect(flights.dueOffsetDays, 60);
  });

  test('an offset counts back calendar days from the trip start', () {
    expect(
      dueDateFromOffset(DateTime(2027, 3, 3, 15), 2),
      DateTime(2027, 3, 1),
    );
  });
}
