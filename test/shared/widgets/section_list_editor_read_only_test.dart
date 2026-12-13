import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/section_list_editor.dart';

/// A read-only [SectionListEditor] (a locked trip page) keeps items with no
/// section apart from the last section, as the editor does (issue #5667).
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required List<SectionGroup<String>> sections,
    required List<String> unsectioned,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SectionListEditor<String>(
            sections: sections,
            unsectionedItems: unsectioned,
            readOnly: true,
            itemId: (item) => item,
            itemBuilder: (_, item) => Text(item),
            addSectionLabel: 'Add section',
            newSectionTitle: 'New section',
            noSectionLabel: 'No section',
            onAddSection: (_) async {},
            onRenameSection: (_, _) async {},
            onReorderSections: (_) async {},
            onDeleteSection: (_, {moveItemsToSectionId}) async {},
            onMoveItem: (_, _, _) async {},
            onDeleteItem: (_) async {},
          ),
        ),
      ),
    ),
  );

  double topOf(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('items with no section sit under a No section heading', (
    tester,
  ) async {
    await pump(
      tester,
      sections: const [
        SectionGroup(id: 's1', title: 'Gear', items: ['Mask']),
      ],
      unsectioned: const ['Book dives'],
    );

    expect(find.text('No section'), findsOneWidget);
    expect(topOf(tester, 'Mask'), lessThan(topOf(tester, 'No section')));
    expect(topOf(tester, 'No section'), lessThan(topOf(tester, 'Book dives')));
  });

  testWidgets('section and No section headings are announced as headings', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      sections: const [
        SectionGroup(id: 's1', title: 'Gear', items: ['Mask']),
      ],
      unsectioned: const ['Book dives'],
    );

    for (final heading in ['Gear', 'No section']) {
      expect(
        tester.getSemantics(find.text(heading)),
        matchesSemantics(label: heading, isHeader: true),
      );
    }
    handle.dispose();
  });

  testWidgets('a checklist with no sections at all shows no heading', (
    tester,
  ) async {
    await pump(tester, sections: const [], unsectioned: const ['Book dives']);

    expect(find.text('Book dives'), findsOneWidget);
    expect(find.text('No section'), findsNothing);
  });

  testWidgets('every item has a section: no No section heading', (
    tester,
  ) async {
    await pump(
      tester,
      sections: const [
        SectionGroup(id: 's1', title: 'Gear', items: ['Mask']),
      ],
      unsectioned: const [],
    );

    expect(find.text('No section'), findsNothing);
  });
}
