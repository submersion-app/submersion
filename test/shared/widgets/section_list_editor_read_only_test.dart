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
    bool inCard = false,
  }) {
    final editor = SectionListEditor<String>(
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
    );
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            // A trip's checklist block hosts the editor inside a card.
            child: inCard ? Card(child: editor) : editor,
          ),
        ),
      ),
    );
  }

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
  });

  testWidgets('headings stay apart inside a card, as on a trip page', (
    tester,
  ) async {
    await pump(
      tester,
      sections: const [
        SectionGroup(id: 's1', title: 'Gear', items: ['Mask']),
      ],
      unsectioned: const ['Book dives'],
      inCard: true,
    );

    for (final heading in ['Gear', 'No section']) {
      expect(
        tester.getSemantics(find.text(heading)),
        matchesSemantics(label: heading, isHeader: true),
      );
    }
  });

  testWidgets('a lone heading inside a card is still its own heading', (
    tester,
  ) async {
    await pump(
      tester,
      sections: const [
        SectionGroup(id: 's1', title: 'Gear', items: ['Mask', 'Fins']),
      ],
      unsectioned: const [],
      inCard: true,
    );

    expect(
      tester.getSemantics(find.text('Gear')),
      matchesSemantics(label: 'Gear', isHeader: true),
    );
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
