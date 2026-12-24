import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/condition_trend.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_exposure_totals.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_trend_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_exposure_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_observation_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_tag_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/service_clock_snapshot_override.dart';

class _MockServiceRecordNotifier
    extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _MockServiceRecordNotifier() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The detail page for gear the diver does not own (issue #3326).
void main() {
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  const id = 'wing';

  Future<void> pump(WidgetTester tester, EquipmentItem item) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 2400);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/equipment/$id',
      routes: [
        GoRoute(
          path: '/equipment/:id',
          builder: (context, state) =>
              const EquipmentDetailPage(equipmentId: id),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          equipmentItemProvider(id).overrideWith((ref) async => item),
          equipmentItemProvider('host').overrideWith(
            (ref) async => const EquipmentItem(
              id: 'host',
              name: 'Rig',
              type: EquipmentType.rebreather,
            ),
          ),
          equipmentDiveCountProvider(id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(id).overrideWith((ref) async => 0),
          serviceRecordNotifierProvider(
            id,
          ).overrideWith((ref) => _MockServiceRecordNotifier()),
          serviceClockStatusesProvider(
            id,
          ).overrideWith((ref) async => const []),
          serviceClockSnapshotOverride(id),
          equipmentComponentsProvider(id).overrideWith((ref) async => const []),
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
          equipmentRollupClockProvider.overrideWith((ref) async => {}),
          tagsForEquipmentProvider(id).overrideWith((ref) async => const []),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final rental = EquipmentItem(
    id: id,
    name: 'Zeagle',
    type: EquipmentType.bcd,
    status: EquipmentStatus.notOwned,
    isActive: false,
    serialNumber: 'SN-77',
    purchasePrice: 900,
    purchaseDate: DateTime(2024, 5, 6),
    parentEquipmentId: 'host',
    attributes: [
      for (final (key, text) in [
        (EquipmentAttrKeys.borrowedFrom, 'Reef Divers'),
        (EquipmentAttrKeys.sku, 'SKU-1'),
        (EquipmentAttrKeys.retailer, 'Some Shop'),
        (EquipmentAttrKeys.productUrl, 'https://example.com/p'),
      ])
        EquipmentAttribute.curated(equipmentId: id, key: key, valueText: text),
    ],
  );

  testWidgets('it says whose it is and nothing about owning it', (
    tester,
  ) async {
    await pump(tester, rental);

    // The header's badge and the Status row.
    expect(find.text('Not owned'), findsNWidgets(2));
    expect(find.text('From'), findsOneWidget);
    expect(find.text('Reef Divers'), findsOneWidget);
    for (final hidden in [
      'SN-77',
      'SKU-1',
      'Some Shop',
      'Purchase Date',
      'Purchase Price',
      'Owned For',
      'Rig',
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    expect(find.textContaining('example.com'), findsNothing);
    expect(find.textContaining('Installed in'), findsNothing);
    expect(find.text('Service clocks'), findsNothing);
  });

  testWidgets('with no From there is no From row', (tester) async {
    await pump(tester, rental.copyWith(attributes: const []));
    expect(find.text('From'), findsNothing);
  });

  testWidgets('once it is the diver\'s, what was hidden is back', (
    tester,
  ) async {
    await pump(
      tester,
      rental.copyWith(status: EquipmentStatus.active, isActive: true),
    );
    for (final shown in ['SN-77', 'SKU-1', 'Some Shop', 'Purchase Price']) {
      expect(find.text(shown), findsOneWidget, reason: shown);
    }
    // Kept with the item, but it only means something while it is not theirs.
    expect(find.text('From'), findsNothing);
  });
}
