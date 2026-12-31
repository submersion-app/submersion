part of 'equipment_list_content_test.dart';

/// The hose length sort (issue #2149): the page orders hoses by length and
/// tells each row to show it, and only under that sort.
void _hoseLengthSortTests() {
  group('hose length sort (#2149)', () {
    EquipmentItem hose(String id, String name, double? metres) => EquipmentItem(
      id: id,
      name: name,
      type: EquipmentType.hose,
      attributes: [
        if (metres != null)
          EquipmentAttribute.curated(
            equipmentId: id,
            key: EquipmentAttrKeys.hoseLength,
            valueNum: metres,
          ),
      ],
    );

    final items = [
      hose('h1', 'Long hose', 2.1),
      hose('h2', 'Spare hose', null),
      hose('h3', 'Short hose', 0.15),
      hose('h4', 'LP hose', 0.56),
    ];

    Future<void> pumpList(
      WidgetTester tester,
      EquipmentSortField field, {
      ListViewMode viewMode = ListViewMode.detailed,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final overrides = await _buildPhoneOverrides(
        items: items,
        viewMode: viewMode,
        sort: SortState(field: field, direction: SortDirection.ascending),
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: overrides,
          child: const EquipmentListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('orders hoses shortest first and shows each length', (
      tester,
    ) async {
      await pumpList(tester, EquipmentSortField.hoseLength);

      final tiles = tester.widgetList<EquipmentListTile>(
        find.byType(EquipmentListTile),
      );
      expect(tiles.map((t) => t.item.name), [
        'Short hose',
        'LP hose',
        'Long hose',
        'Spare hose',
      ]);
      expect(tiles.map((t) => t.showHoseLength), everyElement(isTrue));
    });

    testWidgets('dense rows show the length too', (tester) async {
      await pumpList(
        tester,
        EquipmentSortField.hoseLength,
        viewMode: ListViewMode.dense,
      );

      final tiles = tester.widgetList<DenseEquipmentListTile>(
        find.byType(DenseEquipmentListTile),
      );
      expect(tiles, isNotEmpty);
      expect(tiles.map((t) => t.showHoseLength), everyElement(isTrue));
    });

    testWidgets('other sorts never show the length', (tester) async {
      await pumpList(tester, EquipmentSortField.name);

      final tiles = tester.widgetList<EquipmentListTile>(
        find.byType(EquipmentListTile),
      );
      expect(tiles, isNotEmpty);
      expect(tiles.map((t) => t.showHoseLength), everyElement(isFalse));
    });
  });
}
