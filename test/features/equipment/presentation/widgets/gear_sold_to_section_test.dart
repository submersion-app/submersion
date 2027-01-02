import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_bought_from_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// "Sold to" on a buddy's page and "Sold here" on a dive centre's (issue
/// #6254): the gear the diver sold them, hidden when there is none.
void main() {
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  EquipmentItem item(
    String id, {
    String? buddy = 'b1',
    String? centre,
    DateTime? sold,
    EquipmentStatus status = EquipmentStatus.sold,
  }) => EquipmentItem(
    id: id,
    name: id,
    type: EquipmentType.regulator,
    status: status,
    isActive: false,
    purchaseDate: DateTime(2019, 4, 12),
    buyerBuddyId: buddy,
    buyerDiveCenterId: centre,
    attributes: [
      if (sold != null)
        EquipmentAttribute.curated(
          equipmentId: id,
          key: EquipmentAttrKeys.ownershipEndDate,
          valueNum: sold.millisecondsSinceEpoch.toDouble(),
        ),
    ],
  );

  Future<void> pump(
    WidgetTester tester,
    List<EquipmentItem> items, {
    String? buddyId = 'b1',
    String? centerId,
    String title = 'Sold to Anna Berg',
    GearBoughtFromFrame frame = GearBoughtFromFrame.card,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const Text('ABOVE'),
                  GearBoughtFromSection(
                    buddyId: buddyId,
                    centerId: centerId,
                    title: title,
                    role: GearContactRole.buyer,
                    frame: frame,
                  ),
                ],
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/equipment/:id',
          builder: (context, state) =>
              Text('ITEM ${state.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          allEquipmentProvider.overrideWith((ref) async => items),
        ].cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final showAll = find.byKey(const ValueKey('gear_sold_show_all'));

  testWidgets('nothing sold draws nothing', (tester) async {
    await pump(tester, [
      item('other', buddy: 'b2'),
      // Left by a sync on gear that is not Sold.
      item('stray', status: EquipmentStatus.retired),
    ]);
    expect(find.text('Sold to Anna Berg'), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('one item shows the day it sold, not its purchase', (
    tester,
  ) async {
    await pump(tester, [item('Apeks XTX50', sold: DateTime(2026, 3, 12))]);
    expect(find.text('Sold to Anna Berg'), findsOneWidget);
    expect(find.text('Sold Mar 12, 2026'), findsOneWidget);
    expect(find.textContaining('Bought'), findsNothing);
    expect(showAll, findsNothing);
  });

  testWidgets('an undated sale has no date and does not repeat Sold', (
    tester,
  ) async {
    await pump(tester, [item('reg')]);
    expect(tester.widget<ListTile>(find.byType(ListTile)).subtitle, isNull);
  });

  testWidgets('many items show five and expand in place', (tester) async {
    await pump(tester, [
      for (var i = 0; i < 7; i++) item('item $i', sold: DateTime(2020 + i)),
    ]);
    expect(find.byType(ListTile), findsNWidgets(5));
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(7));
  });

  testWidgets('a dive centre lists what was sold there', (tester) async {
    await pump(
      tester,
      [item('wing', buddy: null, centre: 'c1', sold: DateTime(2024))],
      buddyId: null,
      centerId: 'c1',
      title: 'Sold here',
      frame: GearBoughtFromFrame.divided,
    );
    expect(find.text('Sold here'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('gear_sold_wing')));
    await tester.pumpAndSettle();
    expect(find.text('ITEM wing'), findsOneWidget);
  });
}
