import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_observation_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_record_dialog.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/domain/entities/condition_trend.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_exposure_totals.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_trend_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_exposure_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/service_clock_snapshot_override.dart';

const _equipment = EquipmentItem(
  id: 'equip-svc',
  name: 'Primary Reg',
  type: EquipmentType.regulator,
);

ServiceRecord _record({
  required String id,
  double? cost,
  String currency = 'USD',
}) {
  return ServiceRecord(
    id: id,
    equipmentId: _equipment.id,
    serviceCategory: ServiceCategory.annual,
    serviceDate: DateTime(2026, 1, 1),
    cost: cost,
    currency: currency,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

class _SeededServiceRecordNotifier
    extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _SeededServiceRecordNotifier(List<ServiceRecord> records)
    : super(AsyncValue.data(records));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  Future<void> pumpDetail(
    WidgetTester tester, {
    required List<ServiceRecord> records,
    String defaultCurrency = 'USD',
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 2400);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final settings = MockSettingsNotifier();
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await settings.setDefaultCurrency(defaultCurrency);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          equipmentItemProvider(
            _equipment.id,
          ).overrideWith((ref) async => _equipment),
          equipmentDiveCountProvider(
            _equipment.id,
          ).overrideWith((ref) async => 0),
          equipmentTripCountProvider(
            _equipment.id,
          ).overrideWith((ref) async => 0),
          equipmentComponentsProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          equipmentPartOfProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          equipmentExposureTotalsProvider(
            _equipment.id,
          ).overrideWith((ref) async => EquipmentExposureTotals.empty),
          equipmentConditionProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          conditionTrendProvider((
            equipmentId: _equipment.id,
            kind: null,
          )).overrideWith((ref) async => null),
          conditionTrendProvider((
            equipmentId: _equipment.id,
            kind: ConditionTrendKind.scrubberMinutes,
          )).overrideWith((ref) async => null),
          childEquipmentProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          observationsForEquipmentProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          equipmentWorstClockProvider.overrideWith((ref) async => {}),
          serviceRecordNotifierProvider(
            _equipment.id,
          ).overrideWith((ref) => _SeededServiceRecordNotifier(records)),
          serviceClockStatusesProvider(
            _equipment.id,
          ).overrideWith((ref) async => const []),
          serviceClockSnapshotOverride(_equipment.id),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: EquipmentDetailPage(equipmentId: _equipment.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // `.first` because a per-currency total and its record row can render the
  // same formatted string, which would make the target ambiguous.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder.first,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  group('service record cost display', () {
    testWidgets('a record shows its own currency, not a hardcoded dollar', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        records: [_record(id: 'r1', cost: 120, currency: 'EUR')],
      );

      final expected = formatMoney(120, 'EUR');
      await scrollTo(tester, find.text(expected));
      // Only the record row shows the fully formatted amount; the total
      // row's currency is already stated in its label, so its own amount is
      // plain (see formatAmountOnly) rather than repeating it.
      expect(find.text(expected), findsOneWidget);
      expect(expected, contains('€'));
      expect(find.text('Total Service Cost (EUR)'), findsOneWidget);
      expect(find.text(formatAmountOnly(120, 'EUR')), findsOneWidget);
    });

    testWidgets('total cost is split per currency, never added together', (
      tester,
    ) async {
      // The regression: 100 EUR + 900 USD once rendered as a single "$1000".
      await pumpDetail(
        tester,
        records: [
          _record(id: 'r1', cost: 100, currency: 'EUR'),
          _record(id: 'r2', cost: 900, currency: 'USD'),
        ],
      );

      await scrollTo(tester, find.text(formatMoney(900, 'USD')));

      // One total row per currency, each naming the currency it counts. A
      // single combined row would give exactly one label.
      expect(find.text('Total Service Cost (USD)'), findsOneWidget);
      expect(find.text('Total Service Cost (EUR)'), findsOneWidget);
      // Each currency's own figure appears, and the naive sum never does.
      expect(find.text(formatMoney(900, 'USD')), findsWidgets);
      expect(find.text(formatMoney(100, 'EUR')), findsWidgets);
      expect(find.text(formatMoney(1000, 'USD')), findsNothing);
      expect(find.text(formatMoney(1000, 'EUR')), findsNothing);
    });

    testWidgets('a blank stored currency falls back to the diver default', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        records: [_record(id: 'r1', cost: 40, currency: '')],
        defaultCurrency: 'GBP',
      );

      await scrollTo(tester, find.text('Total Service Cost (GBP)'));
      expect(find.text('Total Service Cost (GBP)'), findsOneWidget);
      // The record's own row has a blank stored currency, so formatMoney
      // prints it with no symbol too - coincidentally the same plain "40.00"
      // as the total row's amount, hence two matches rather than one.
      expect(find.text(formatAmountOnly(40, 'GBP')), findsNWidgets(2));
    });

    testWidgets('records without a cost produce no total row', (tester) async {
      await pumpDetail(tester, records: [_record(id: 'r1')]);

      expect(find.textContaining('Total Service Cost'), findsNothing);
    });
  });

  group('ServiceRecordDialog currency', () {
    Future<DropdownMenu<String>> pumpDialog(
      WidgetTester tester, {
      ServiceRecord? existing,
      String defaultCurrency = 'USD',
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            serviceKindsProvider.overrideWith((ref) async => const []),
          ].cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ServiceRecordDialog(
                equipmentId: _equipment.id,
                existingRecord: existing,
                onSave: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final menu = find.byType(DropdownMenu<String>);
      await tester.scrollUntilVisible(
        menu,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      return tester.widget<DropdownMenu<String>>(menu);
    }

    testWidgets('a new record opens in the diver default currency', (
      tester,
    ) async {
      final menu = await pumpDialog(tester, defaultCurrency: 'SEK');

      expect(menu.controller?.text, 'SEK');
      // The cost field's prefix tracks the selected currency.
      final cost = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('service-record-cost')),
          matching: find.byType(TextField),
        ),
      );
      expect(cost.decoration?.prefixText, '${moneySymbol('SEK')} ');
    });

    testWidgets('editing keeps the currency the record was priced in', (
      tester,
    ) async {
      final menu = await pumpDialog(
        tester,
        existing: _record(id: 'r1', cost: 75, currency: 'EUR'),
        defaultCurrency: 'USD',
      );

      // The stored currency wins over the diver's default when editing --
      // otherwise saving would silently reprice the record.
      expect(menu.controller?.text, 'EUR');
    });

    testWidgets('a stored code outside the presets is still offered', (
      tester,
    ) async {
      final menu = await pumpDialog(
        tester,
        existing: _record(id: 'r1', cost: 75, currency: 'ISK'),
      );

      expect(menu.controller?.text, 'ISK');
      expect(menu.dropdownMenuEntries.map((e) => e.value).first, 'ISK');
    });
  });
}
