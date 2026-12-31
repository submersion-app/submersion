import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/condition_trend.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_exposure_totals.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_trend_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_exposure_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_observation_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/equipment_media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

class _NoServiceRecords extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _NoServiceRecords() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The gear page's Sale group (issue #6254): when a sold item sold, for how
/// much and to whom. Gear that is not Sold has none.
void main() {
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  final t = DateTime(2025);
  final anna = Buddy(id: 'b1', name: 'Anna B.', createdAt: t, updatedAt: t);
  final anchor = DiveCenter(
    id: 'c1',
    name: 'Anchor Dive',
    createdAt: t,
    updatedAt: t,
  );

  final when = DateTime(2026, 12, 20);

  EquipmentItem item({
    EquipmentStatus status = EquipmentStatus.sold,
    DateTime? end,
    double? price,
    String? buddy,
    String? centre,
    String? buyer,
  }) => EquipmentItem(
    id: 'e9',
    name: 'MK25 EVO',
    type: EquipmentType.regulator,
    status: status,
    isActive: status == EquipmentStatus.active,
    purchasePrice: 640,
    purchaseCurrency: 'EUR',
    salePrice: price,
    saleCurrency: price == null ? null : 'EUR',
    buyerBuddyId: buddy,
    buyerDiveCenterId: centre,
    attributes: [
      if (end != null)
        EquipmentAttribute.curated(
          equipmentId: 'e9',
          key: 'ownership_end_date',
          valueNum: end.millisecondsSinceEpoch.toDouble(),
        ),
      if (buyer != null)
        EquipmentAttribute.curated(
          equipmentId: 'e9',
          key: 'buyer',
          valueText: buyer,
        ),
    ],
  );

  Future<void> pump(
    WidgetTester tester,
    EquipmentItem equipment, {
    Size size = const Size(600, 2000),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final id = equipment.id;
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/equipment/$id',
      routes: [
        GoRoute(
          path: '/equipment/:id',
          builder: (context, state) =>
              EquipmentDetailPage(equipmentId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/buddies/:id',
          builder: (context, state) =>
              Text('BUDDY ${state.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/dive-centers/:id',
          builder: (context, state) =>
              Text('CENTER ${state.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          allBuddiesProvider.overrideWith((ref) async => [anna]),
          allDiveCentersProvider.overrideWith((ref) async => [anchor]),
          equipmentItemProvider(id).overrideWith((ref) async => equipment),
          equipmentDiveCountProvider(id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(id).overrideWith((ref) async => 0),
          equipmentComponentsProvider(id).overrideWith((ref) async => const []),
          equipmentPartOfProvider(id).overrideWith((ref) async => const []),
          equipmentExposureTotalsProvider(
            id,
          ).overrideWith((ref) async => EquipmentExposureTotals.empty),
          equipmentConditionProvider(id).overrideWith((ref) async => const []),
          conditionTrendProvider((
            equipmentId: id,
            kind: null,
          )).overrideWith((ref) async => null),
          conditionTrendProvider((
            equipmentId: id,
            kind: ConditionTrendKind.scrubberMinutes,
          )).overrideWith((ref) async => null),
          childEquipmentProvider(id).overrideWith((ref) async => const []),
          observationsForEquipmentProvider(
            id,
          ).overrideWith((ref) async => const []),
          equipmentWorstClockProvider.overrideWith((ref) async => {}),
          serviceRecordNotifierProvider(
            id,
          ).overrideWith((ref) => _NoServiceRecords()),
          mediaForEquipmentProvider(
            id,
          ).overrideWith((ref) async => const <MediaItem>[]),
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

  final link = find.byKey(const ValueKey('equipment-detail-buyer-link'));
  final group = find.text('Sale');

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('a full sale has its own group after Purchase', (tester) async {
    await pump(tester, item(end: when, price: 250, buddy: 'b1', buyer: 'Anna'));

    expect(group, findsOneWidget);
    expect(find.text('Sold on'), findsOneWidget);
    expect(find.text('Dec 20, 2026'), findsOneWidget);
    expect(find.text('Sale Price'), findsOneWidget);
    expect(find.text('\u20AC250.00'), findsOneWidget);
    expect(find.text('Buyer'), findsOneWidget);
    // The date sits with the sale, not under About.
    expect(top(tester, 'Purchase'), lessThan(top(tester, 'Sale')));
    expect(top(tester, 'Sale'), lessThan(top(tester, 'Sold on')));

    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('BUDDY b1'), findsOneWidget);
  });

  testWidgets('a linked dive centre opens it', (tester) async {
    await pump(tester, item(centre: 'c1', buyer: 'Anchor'));
    expect(find.text('Anchor Dive'), findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('CENTER c1'), findsOneWidget);
  });

  testWidgets('rows with no value are left out, a price of zero is not', (
    tester,
  ) async {
    await pump(tester, item(price: 0));
    expect(group, findsOneWidget);
    expect(find.text('\u20AC0.00'), findsOneWidget);
    expect(find.text('Sold on'), findsNothing);
    expect(find.text('Buyer'), findsNothing);
  });

  testWidgets('a typed buyer is plain text', (tester) async {
    await pump(tester, item(buyer: 'Lars Holm'));
    expect(find.text('Lars Holm'), findsOneWidget);
    expect(link, findsNothing);
  });

  testWidgets('Sold gear with nothing recorded has no Sale group', (
    tester,
  ) async {
    await pump(tester, item());
    expect(find.text('Sale'), findsNothing);
  });

  testWidgets('Retired gear keeps its date under About', (tester) async {
    await pump(tester, item(status: EquipmentStatus.retired, end: when));
    expect(find.text('Sale'), findsNothing);
    expect(find.text('Retired on'), findsOneWidget);
    expect(top(tester, 'Retired on'), lessThan(top(tester, 'Purchase')));
  });

  testWidgets('a sale a sync left on gear in hand is not shown', (
    tester,
  ) async {
    await pump(
      tester,
      item(
        status: EquipmentStatus.active,
        price: 250,
        buddy: 'b1',
        buyer: 'Anna',
      ),
    );
    expect(find.text('Sale'), findsNothing);
    expect(find.text('Sale Price'), findsNothing);
    expect(find.text('Buyer'), findsNothing);
  });

  testWidgets('a long buyer and a large price fit a narrow phone', (
    tester,
  ) async {
    await pump(
      tester,
      item(
        end: when,
        price: 12345678.99,
        buyer: 'Maximiliana Oberhuber-Schwarzenbacher of the Lake Club',
      ),
      size: const Size(320, 3000),
    );
    expect(find.text('Buyer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
