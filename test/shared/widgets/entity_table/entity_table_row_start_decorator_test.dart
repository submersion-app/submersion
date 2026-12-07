import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/models/entity_table_config.dart';

import 'entity_table_test_harness.dart';

/// Wraps a row in a keyed box so the tests can find which rows were marked
/// and which section of the row the decorator received.
Widget _mark(TestEntity entity, Widget row, bool filled) => entity.count > 0
    ? KeyedSubtree(key: ValueKey('mark-${entity.id}'), child: row)
    : row;

const _entities = [TestEntity('a', 'Alpha', 1), TestEntity('b', 'Bravo', 0)];

Finder _markOf(String id) => find.byKey(ValueKey('mark-$id'));

void main() {
  testWidgets('wraps the pinned part of each row it marks, once', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestTable(entities: _entities, rowStartDecorator: _mark),
    );
    await tester.pump();

    expect(_markOf('a'), findsOneWidget);
    expect(_markOf('b'), findsNothing);
    // The pinned name cell sits inside the mark; the scrolling count cell
    // does not, so the mark stays put when the table scrolls sideways.
    expect(
      find.descendant(of: _markOf('a'), matching: find.text('Alpha')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _markOf('a'), matching: find.text('1')),
      findsNothing,
    );
  });

  testWidgets('wraps the scrolling part when nothing is pinned', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestTable(
        entities: _entities,
        config: EntityTableViewConfig<TestField>(
          columns: [
            EntityTableColumnConfig(field: TestField.entityName),
            EntityTableColumnConfig(field: TestField.entityCount),
          ],
        ),
        rowStartDecorator: _mark,
      ),
    );
    await tester.pump();

    expect(_markOf('a'), findsOneWidget);
    expect(
      find.descendant(of: _markOf('a'), matching: find.text('Alpha')),
      findsOneWidget,
    );
  });

  testWidgets('tells the decorator which row wears the highlight fill', (
    tester,
  ) async {
    final filled = <String, bool>{};
    await tester.pumpWidget(
      buildTestTable(
        entities: _entities,
        highlightedId: 'a',
        rowStartDecorator: (entity, row, isFilled) {
          filled[entity.id] = isFilled;
          return row;
        },
      ),
    );
    await tester.pump();

    expect(filled, {'a': true, 'b': false});
  });

  testWidgets('a marked row still takes taps', (tester) async {
    String? tapped;
    await tester.pumpWidget(
      buildTestTable(
        entities: _entities,
        rowStartDecorator: _mark,
        onEntityTap: (id) => tapped = id,
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Alpha'));
    expect(tapped, 'a');
  });

  testWidgets('leaves rows unwrapped when no decorator is given', (
    tester,
  ) async {
    await tester.pumpWidget(buildTestTable(entities: _entities));
    await tester.pump();

    expect(_markOf('a'), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
  });
}
