import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/section_list_editor.dart';

/// On a phone an editable item row keeps its title readable: delete and the
/// reorder arrows fold into one menu beside the drag handle, instead of four
/// buttons squeezing the title to a letter per line (issue #5667).
void main() {
  Future<({List<String> deleted, List<(String, String?, List<String>)> moved})>
  pump(WidgetTester tester, {required double width}) async {
    final deleted = <String>[];
    final moved = <(String, String?, List<String>)>[];
    await tester.pumpWidget(
      MaterialApp(
        // The menu labels asserted below are the English framework strings.
        locale: const Locale('en'),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: SingleChildScrollView(
                child: SectionListEditor<String>(
                  sections: const [
                    SectionGroup(
                      id: 's1',
                      title: 'Gear',
                      items: ['Mask', 'Fins'],
                    ),
                  ],
                  itemId: (item) => item,
                  itemBuilder: (_, item) => Text(item),
                  addSectionLabel: 'Add section',
                  newSectionTitle: 'New section',
                  noSectionLabel: 'No section',
                  onAddSection: (_) async {},
                  onRenameSection: (_, _) async {},
                  onReorderSections: (_) async {},
                  onDeleteSection: (_, {moveItemsToSectionId}) async {},
                  onMoveItem: (id, section, ordered) async =>
                      moved.add((id, section, ordered)),
                  onDeleteItem: (item) async => deleted.add(item),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return (deleted: deleted, moved: moved);
  }

  Finder rowMenu(String item) => find.descendant(
    of: find.ancestor(of: find.text(item), matching: find.byType(Row)).first,
    matching: find.byIcon(Icons.more_vert),
  );

  testWidgets('a narrow row folds delete and reorder into one menu', (
    tester,
  ) async {
    await pump(tester, width: 320);

    expect(rowMenu('Mask'), findsOneWidget);
    // Only the section header keeps its own delete button.
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
  });

  testWidgets('the menu deletes the item', (tester) async {
    final calls = await pump(tester, width: 320);

    await tester.tap(rowMenu('Mask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(calls.deleted, ['Mask']);
  });

  testWidgets('the menu moves the item down, and offers no move up first', (
    tester,
  ) async {
    final calls = await pump(tester, width: 320);

    await tester.tap(rowMenu('Mask'));
    await tester.pumpAndSettle();
    final moveUp = tester.widget<PopupMenuItem<Object?>>(
      find.ancestor(
        of: find.text('Move up'),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
      ),
    );
    expect(moveUp.enabled, isFalse);
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();

    expect(calls.moved, hasLength(1));
    final (id, section, ordered) = calls.moved.single;
    expect((id, section), ('Mask', 's1'));
    expect(ordered, ['Fins', 'Mask']);
  });

  testWidgets('the menu moves a later item up', (tester) async {
    final calls = await pump(tester, width: 320);

    await tester.tap(rowMenu('Fins'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();

    expect(calls.moved, hasLength(1));
    final (id, section, ordered) = calls.moved.single;
    expect((id, section), ('Fins', 's1'));
    expect(ordered, ['Fins', 'Mask']);
  });

  testWidgets('a wide row keeps its buttons', (tester) async {
    await pump(tester, width: 800);

    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNWidgets(3));
  });
}
