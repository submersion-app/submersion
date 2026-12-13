import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';

const _backgroundKey = ValueKey('background');
const _decorationKey = ValueKey('decoration');

Future<void> _pump(WidgetTester tester, Widget item) => tester.pumpWidget(
  ProviderScope(
    overrides: [accentListIconsProvider.overrideWithValue(false)],
    child: MaterialApp(
      home: Scaffold(body: ListView(children: [item])),
    ),
  ),
);

EntityListItem _item({
  bool isSelected = false,
  bool decorated = false,
  Color? fill,
}) => EntityListItem(
  featureId: 'sites',
  title: 'Blue Corner',
  leading: const EntityListLeading(child: Icon(Icons.location_on)),
  isSelected: isSelected,
  fill: fill,
  onTap: () {},
  background: (context, content) =>
      Container(key: _backgroundKey, color: Colors.indigo, child: content),
  decoration: decorated
      ? (row) => KeyedSubtree(key: _decorationKey, child: row)
      : null,
);

void main() {
  testWidgets('background wraps the content full-bleed', (tester) async {
    await _pump(tester, _item());
    final row = tester.getRect(find.byKey(EntityListItem.surfaceKey));
    final background = tester.getRect(find.byKey(_backgroundKey));
    expect(background.left, row.left);
    expect(background.right, row.right);
    expect(background.top, row.top);
    // The divider is drawn over the background's bottom edge.
    expect(background.bottom, row.bottom);
  });

  testWidgets('a fill under a background only picks colours', (tester) async {
    await _pump(tester, _item(fill: Colors.white));
    expect(
      tester.widget<Material>(find.byKey(EntityListItem.surfaceKey)).color,
      Colors.transparent,
    );
  });

  testWidgets('background is dropped while the row is tinted', (tester) async {
    await _pump(tester, _item(isSelected: true));
    expect(find.byKey(_backgroundKey), findsNothing);
  });

  testWidgets('decoration wraps the whole row including the divider', (
    tester,
  ) async {
    await _pump(tester, _item(decorated: true));
    expect(
      find.descendant(
        of: find.byKey(_decorationKey),
        matching: find.byKey(EntityListItem.dividerKey),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the ink splash covers the row with square corners', (
    tester,
  ) async {
    await _pump(tester, _item());
    final ink = tester.widget<InkWell>(
      find.descendant(
        of: find.byType(EntityListItem),
        matching: find.byType(InkWell),
      ),
    );
    expect(ink.borderRadius, isNull);
    expect(ink.customBorder, isNull);
  });
}
