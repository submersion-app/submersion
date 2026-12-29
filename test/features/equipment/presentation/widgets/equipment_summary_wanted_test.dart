import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_summary_widget.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

EquipmentItem _item(
  String id,
  double? price, {
  EquipmentStatus status = EquipmentStatus.active,
  bool? isActive,
  String currency = 'USD',
  List<EquipmentAttribute> attributes = const [],
}) => EquipmentItem(
  id: id,
  name: 'Item $id',
  type: EquipmentType.regulator,
  status: status,
  isActive: isActive ?? status != EquipmentStatus.wanted,
  purchasePrice: price,
  purchaseCurrency: currency,
  attributes: attributes,
);

/// Wishlist gear in the Equipment summary (#2025): kept out of the owned
/// totals and shown on cards of its own.
void main() {
  Future<void> pumpSummary(
    WidgetTester tester,
    List<EquipmentItem> equipment, {
    String defaultCurrency = 'USD',
    List<EquipmentItem> serviceDue = const [],
    List<DueClock> dueClocks = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final settings = MockSettingsNotifier();
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await settings.setDefaultCurrency(defaultCurrency);

    final router = GoRouter(
      initialLocation: '/equipment',
      routes: [
        GoRoute(
          path: '/equipment',
          builder: (context, state) => const EquipmentSummaryWidget(),
        ),
      ],
    );

    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          allEquipmentProvider.overrideWith((ref) async => equipment),
          serviceDueEquipmentProvider.overrideWith(
            (ref, _) async => serviceDue,
          ),
          dueClocksProvider.overrideWith((ref) async => dueClocks),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('wanted gear stays out of the owned totals', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSummary(tester, [
      _item('a', 300),
      _item('w', 900, status: EquipmentStatus.wanted),
    ]);

    expect(find.bySemanticsLabel('Total Items: 1'), findsWidgets);
    expect(find.bySemanticsLabel('Active: 1'), findsWidgets);
    expect(find.bySemanticsLabel('Total Value (USD): \$300'), findsWidgets);
    // Nor is it listed among the recent (owned) equipment.
    expect(find.text('Item w'), findsNothing);
    handle.dispose();
  });

  // Issue #5838: a rental is in the kit, but was never bought.
  testWidgets('a rental counts as an item and adds nothing to the value', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpSummary(tester, [
      _item('a', 300),
      _item('r', 900, status: EquipmentStatus.rental),
    ]);

    expect(find.bySemanticsLabel('Total Items: 2'), findsWidgets);
    expect(find.bySemanticsLabel('Total Value (USD): \$300'), findsWidgets);
    handle.dispose();
  });

  testWidgets('wanted gear gets its own count and value cards', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSummary(tester, [
      _item('a', 300),
      _item('w1', 900, status: EquipmentStatus.wanted),
      _item('w2', 100, status: EquipmentStatus.wanted, currency: 'EUR'),
    ]);

    expect(find.bySemanticsLabel('Wanted: 2'), findsWidgets);
    expect(find.bySemanticsLabel('Wanted Value (USD): \$900'), findsWidgets);
    expect(find.text('Wanted Value (EUR)'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('no wishlist, no wanted cards', (tester) async {
    await pumpSummary(tester, [_item('a', 300)]);

    expect(find.text('Wanted'), findsNothing);
    expect(find.textContaining('Wanted Value'), findsNothing);
  });

  testWidgets(
    'gear not owned is counted while kept, and never valued (#3326)',
    (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSummary(tester, [
        _item('a', 300),
        _item('k', 300, status: EquipmentStatus.rental),
        _item('r', 300, status: EquipmentStatus.rental, isActive: false),
      ]);

      expect(find.bySemanticsLabel('Total Items: 2'), findsWidgets);
      expect(find.bySemanticsLabel('Active: 2'), findsWidgets);
      expect(find.bySemanticsLabel('Total Value (USD): \$300'), findsWidgets);
      expect(find.text('Item k'), findsOneWidget);
      expect(find.text('Item r'), findsNothing);
      expect(find.text('Wanted'), findsNothing);
      handle.dispose();
    },
  );

  testWidgets('same-named recent equipment shows its sizes', (tester) async {
    EquipmentItem sized(String id, String size) => _item(
      id,
      null,
      attributes: [
        EquipmentAttribute(
          id: 'size-$id',
          equipmentId: id,
          key: EquipmentAttrKeys.size,
          valueText: size,
        ),
      ],
    ).copyWith(name: 'Boots');

    await pumpSummary(tester, [sized('boots-7', '7'), sized('boots-9', '9')]);

    expect(find.textContaining('7'), findsOneWidget);
    expect(find.textContaining('9'), findsOneWidget);
  });

  testWidgets('recent equipment shows its size when its namesake is not in '
      'the preview', (tester) async {
    EquipmentItem boots(String size) => _item(
      'boots-$size',
      null,
      attributes: [
        EquipmentAttribute(
          id: 'size-$size',
          equipmentId: 'boots-$size',
          key: EquipmentAttrKeys.size,
          valueText: size,
        ),
      ],
    ).copyWith(name: 'Boots');

    await pumpSummary(tester, [
      boots('XL'),
      _item('a', null),
      _item('b', null),
      boots('XS'),
    ]);

    expect(find.textContaining('XL'), findsOneWidget);
    expect(find.textContaining('XS'), findsNothing);
  });

  testWidgets("a fill card's price stays out of the owned total (#6093)", (
    tester,
  ) async {
    await pumpSummary(tester, [
      _item('a', 500),
      fillCard(price: 75, currency: 'USD'),
    ]);
    expect(find.textContaining('500'), findsWidgets);
    expect(find.textContaining('575'), findsNothing);
  });
}
