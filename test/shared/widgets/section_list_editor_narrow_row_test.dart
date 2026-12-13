import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/section_list_editor.dart';

/// On a phone an editable item row keeps its title readable: delete and the
/// reorder arrows fold into one menu beside the drag handle, instead of four
/// buttons squeezing the title to a letter per line (issue #5667).
void main() {
  Widget editor({
    required double width,
    required List<String> deleted,
    required List<(String, String?, List<String>)> moved,
    List<String> gear = const ['Mask', 'Fins'],
    List<String> unsectioned = const [],
    TextScaler textScaler = TextScaler.noScaling,
  }) => MaterialApp(
    // The menu labels asserted below are the English framework strings.
    locale: const Locale('en'),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: SingleChildScrollView(
                child: SectionListEditor<String>(
                  sections: [
                    SectionGroup(id: 's1', title: 'Gear', items: gear),
                  ],
                  unsectionedItems: unsectioned,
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
    ),
  );

  Future<({List<String> deleted, List<(String, String?, List<String>)> moved})>
  pump(
    WidgetTester tester, {
    required double width,
    List<String> unsectioned = const [],
    TextScaler textScaler = TextScaler.noScaling,
  }) async {
    final deleted = <String>[];
    final moved = <(String, String?, List<String>)>[];
    await tester.pumpWidget(
      editor(
        width: width,
        deleted: deleted,
        moved: moved,
        unsectioned: unsectioned,
        textScaler: textScaler,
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

  testWidgets('the menu moves an item with no section within its own group', (
    tester,
  ) async {
    final calls = await pump(
      tester,
      width: 320,
      unsectioned: const ['Book dives', 'Train tickets'],
    );

    await tester.tap(rowMenu('Book dives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();

    expect(calls.moved, hasLength(1));
    final (id, section, ordered) = calls.moved.single;
    expect((id, section), ('Book dives', null));
    expect(ordered, ['Mask', 'Fins', 'Train tickets', 'Book dives']);
  });

  testWidgets('the menu acts on the list as it is when the choice lands', (
    tester,
  ) async {
    final deleted = <String>[];
    final moved = <(String, String?, List<String>)>[];
    await tester.pumpWidget(
      editor(
        width: 320,
        deleted: deleted,
        moved: moved,
        gear: const ['Mask', 'Fins', 'Snorkel'],
      ),
    );

    await tester.tap(rowMenu('Fins'));
    await tester.pumpAndSettle();
    // Mask goes while the menu is open, leaving Fins first.
    await tester.pumpWidget(
      editor(
        width: 320,
        deleted: deleted,
        moved: moved,
        gear: const ['Fins', 'Snorkel'],
      ),
    );
    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();

    // Against the list it was built from, Fins would have gone before the
    // vanished Mask, which lands it at the bottom.
    expect(moved, isEmpty);
  });

  testWidgets('larger text folds a wider row into the menu', (tester) async {
    await pump(tester, width: 600, textScaler: const TextScaler.linear(2));

    expect(rowMenu('Mask'), findsOneWidget);
  });

  testWidgets('larger text folds a wider row on Android 14 and later too', (
    tester,
  ) async {
    await pump(tester, width: 600, textScaler: const _AndroidNonlinearScaler());

    expect(rowMenu('Mask'), findsOneWidget);
  });

  testWidgets('a move the menu cannot make is announced as disabled', (
    tester,
  ) async {
    await pump(tester, width: 320);

    await tester.tap(rowMenu('Mask'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.text('Move up')),
      isSemantics(hasEnabledState: true, isEnabled: false),
    );
    expect(
      tester.getSemantics(find.text('Move down')),
      isSemantics(hasEnabledState: true, isEnabled: true),
    );
  });

  testWidgets('the No section label is announced as a heading', (tester) async {
    await pump(tester, width: 800, unsectioned: const ['Book dives']);

    expect(
      tester.getSemantics(find.text('No section')),
      matchesSemantics(label: 'No section', isHeader: true),
    );
  });

  testWidgets('a wide row keeps its buttons', (tester) async {
    await pump(tester, width: 800);

    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNWidgets(3));
  });
}

/// Scales text the way Android 14 and later do at 200 %: body sizes double,
/// while sizes past 100 grow far less.
class _AndroidNonlinearScaler extends TextScaler {
  const _AndroidNonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 100 ? fontSize * 2 : fontSize + 100;

  @override
  double get textScaleFactor => 2;
}
