import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The gear editor offers an estimated weight or buoyancy from the closest
/// catalogue model, and marks a value taken that way (issue #5145).
void main() {
  final l = AppLocalizationsEn();
  final catalogue = EquipmentCatalogue(
    EquipmentCatalogueFile(
      format: 1,
      generatedAt: DateTime.utc(2026, 11, 28),
      records: const [
        EquipmentCatalogueRecord(
          id: 'apeks-wtx-d40',
          manufacturer: 'Apeks',
          model: 'WTX-D40',
          type: EquipmentType.wing,
          attributes: {'dry_weight_kg': 2.0},
        ),
      ],
    ),
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  const wing = EquipmentItem(
    id: 'e1',
    name: 'Wing',
    type: EquipmentType.wing,
    brand: 'Apeks',
    model: 'WTX-D30',
  );

  Future<EditSession<EquipmentItem>> pump(
    WidgetTester tester, {
    EquipmentItem item = wing,
    AppSettings settings = const AppSettings(),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2600);
    addTearDown(tester.view.reset);
    final session = EditSession(item);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(settings),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          activeEquipmentProvider.overrideWith((ref) async => const []),
          equipmentDiveCountProvider('e1').overrideWith((ref) async => 0),
          equipmentTripCountProvider('e1').overrideWith((ref) async => 0),
          equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: GearItemDetailsEditor(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  final offerLine = find.byKey(
    const ValueKey('gear-estimate-offer-dry_weight_kg'),
  );
  final sourceLine = find.text(l.equipment_estimate_source('Apeks WTX-D40'));

  testWidgets('an empty weight offers the closest model\'s', (tester) async {
    await pump(tester);
    expect(offerLine, findsOneWidget);
    expect(
      find.descendant(of: offerLine, matching: find.textContaining('WTX-D40')),
      findsOneWidget,
    );
    // Nothing in the catalogue has a buoyancy: no line for it.
    expect(
      find.byKey(const ValueKey('gear-estimate-offer-buoyancy_kg')),
      findsNothing,
    );
  });

  testWidgets('Use fills the field and marks it an estimate', (tester) async {
    final session = await pump(tester);
    await tester.tap(
      find.descendant(
        of: offerLine,
        matching: find.text(l.equipment_estimate_use),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.valueOf(gearAttributeField('dry_weight_kg'))?.valueNum, 2.0);
    expect(
      session.valueOf(gearCatalogueAnswersField).estimates['dry_weight_kg'],
      (from: 'apeks-wtx-d40', value: 2.0),
    );
    expect(offerLine, findsNothing);
    expect(sourceLine, findsOneWidget);
  });

  testWidgets('typing a value over the estimate drops the mark', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(
      find.descendant(
        of: offerLine,
        matching: find.text(l.equipment_estimate_use),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('attr-field-dry_weight_kg')),
      '2.6',
    );
    await tester.pumpAndSettle();
    expect(sourceLine, findsNothing);
    expect(offerLine, findsNothing);
  });

  testWidgets('a pounds diver reads the offer in pounds; kg is stored', (
    tester,
  ) async {
    final session = await pump(
      tester,
      settings: const AppSettings(weightUnit: WeightUnit.pounds),
    );
    expect(
      find.descendant(of: offerLine, matching: find.textContaining('lbs')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: offerLine, matching: find.textContaining('4.4')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: offerLine,
        matching: find.text(l.equipment_estimate_use),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.valueOf(gearAttributeField('dry_weight_kg'))?.valueNum, 2.0);
  });

  testWidgets('nothing in common: no offer', (tester) async {
    await pump(
      tester,
      item: wing.copyWith(brand: 'Other', model: 'X'),
    );
    expect(offerLine, findsNothing);
  });
}
