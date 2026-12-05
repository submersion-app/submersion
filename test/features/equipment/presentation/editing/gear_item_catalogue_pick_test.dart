import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Picking a gear item's model from the catalogue browser (issue #5301).
void main() {
  final catalogue = EquipmentCatalogue(
    EquipmentCatalogueFile(
      format: 1,
      generatedAt: DateTime.utc(2026, 11, 30),
      records: const [
        EquipmentCatalogueRecord(
          id: 'lumo-quad',
          manufacturer: 'Lumo',
          model: 'Quad',
          type: EquipmentType.light,
          attributes: {'lumens': 1200},
        ),
      ],
    ),
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  Future<EditSession<EquipmentItem>> pump(
    WidgetTester tester,
    EquipmentItem item, {
    bool isNew = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    final session = EditSession(item, isNew: isNew);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          activeEquipmentProvider.overrideWith((ref) async => const []),
          equipmentDiveCountProvider(item.id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(item.id).overrideWith((ref) async => 0),
          equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
          catalogueGearByRecordProvider.overrideWith((ref) async => const {}),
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

  Future<void> pickQuad(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('gear-catalogue-browse')));
    await tester.pumpAndSettle();
    // The model typed so far seeds the search; clear it to see every model.
    await tester.enterText(find.byKey(const ValueKey('catalogue-search')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('catalogue-row-lumo-quad')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('catalogue-use-model')));
    await tester.pumpAndSettle();
  }

  const existing = EquipmentItem(
    id: 'e1',
    name: 'Torch',
    type: EquipmentType.light,
    brand: 'Other',
    model: 'Thing',
  );

  testWidgets('a pick renames an existing item through its review', (
    tester,
  ) async {
    final session = await pump(tester, existing);
    await pickQuad(tester);
    // Brand, model and lumens, all ticked.
    await tester.tap(find.text('Apply 3'));
    await tester.pumpAndSettle();
    expect(session.valueOf(gearBrandField), 'Lumo');
    expect(session.valueOf(gearModelField), 'Quad');
    expect(session.valueOf(gearCatalogueIdField), 'lumo-quad');
  });

  testWidgets('a dismissed review leaves the item as it was', (tester) async {
    final session = await pump(tester, existing);
    await pickQuad(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(session.valueOf(gearBrandField), 'Other');
    expect(session.valueOf(gearModelField), 'Thing');
    expect(session.valueOf(gearCatalogueIdField), isNull);
  });

  testWidgets('a new item takes the picked model type', (tester) async {
    final session = await pump(
      tester,
      const EquipmentItem(id: 'n1', name: '', type: EquipmentType.regulator),
      isNew: true,
    );
    await pickQuad(tester);
    await tester.tap(find.text('Apply 3'));
    await tester.pumpAndSettle();
    expect(session.valueOf(gearTypeField), EquipmentType.light);
    expect(session.valueOf(gearBrandField), 'Lumo');
  });

  testWidgets('an existing item of a type the catalogue lacks has no Browse '
      '(final review)', (tester) async {
    await pump(
      tester,
      const EquipmentItem(id: 'e1', name: 'Cam', type: EquipmentType.camera),
    );
    expect(find.byKey(const ValueKey('gear-catalogue-browse')), findsNothing);
  });

  testWidgets('a new item of a type the catalogue lacks can still browse', (
    tester,
  ) async {
    await pump(
      tester,
      const EquipmentItem(id: 'n1', name: '', type: EquipmentType.camera),
      isNew: true,
    );
    expect(find.byKey(const ValueKey('gear-catalogue-browse')), findsOneWidget);
  });

  testWidgets('a new part picked as a light drops a host lights cannot be '
      'fitted to (code review)', (tester) async {
    final session = await pump(
      tester,
      const EquipmentItem(
        id: 'n1',
        name: '',
        type: EquipmentType.battery,
        parentEquipmentId: 'host',
      ),
      isNew: true,
    );
    expect(session.valueOf(gearParentField), 'host');
    await pickQuad(tester);
    await tester.tap(find.text('Apply 3'));
    await tester.pumpAndSettle();
    expect(session.valueOf(gearTypeField), EquipmentType.light);
    expect(session.valueOf(gearParentField), isNull);
  });

  testWidgets('the typed model seeds the search even for an unknown brand '
      '(Copilot)', (tester) async {
    await pump(
      tester,
      const EquipmentItem(
        id: 'e1',
        name: 'Torch',
        type: EquipmentType.light,
        brand: 'Unknown Maker',
        model: 'Quad',
      ),
    );
    await tester.tap(find.byKey(const ValueKey('gear-catalogue-browse')));
    await tester.pumpAndSettle();
    final search = tester.widget<TextField>(
      find.byKey(const ValueKey('catalogue-search')),
    );
    expect(search.controller!.text, 'Quad');
    expect(
      find.byKey(const ValueKey('catalogue-row-lumo-quad')),
      findsOneWidget,
    );
  });

  testWidgets("an existing item's browser keeps its own type", (tester) async {
    await pump(tester, existing);
    await tester.tap(find.byKey(const ValueKey('gear-catalogue-browse')));
    await tester.pumpAndSettle();
    final dropdown = tester.widget<DropdownButtonFormField<EquipmentType>>(
      find.byKey(const ValueKey('catalogue-type')),
    );
    expect(dropdown.onChanged, isNull);
  });
}
