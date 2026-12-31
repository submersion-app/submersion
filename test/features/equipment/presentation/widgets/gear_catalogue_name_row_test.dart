import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_name_row.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The gear editor's brand and model row (issue #5118): the model field
/// suggests the typed brand's models of the item's type.
void main() {
  final catalogue = EquipmentCatalogue(
    EquipmentCatalogueFile(
      format: 1,
      generatedAt: DateTime.utc(2026, 11, 29),
      records: const [
        EquipmentCatalogueRecord(
          id: 'shearwater-perdix-2',
          manufacturer: 'Shearwater',
          model: 'Perdix 2',
          type: EquipmentType.computer,
        ),
        EquipmentCatalogueRecord(
          id: 'shearwater-swift',
          manufacturer: 'Shearwater',
          model: 'Swift',
          type: EquipmentType.transmitter,
        ),
      ],
    ),
  );

  testWidgets('the model field suggests the brand models of the type', (
    tester,
  ) async {
    final brand = TextEditingController(text: 'Shearwater');
    final model = TextEditingController();
    addTearDown(brand.dispose);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
          activeEquipmentProvider.overrideWith(
            (ref) async => const <EquipmentItem>[],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: GearCatalogueNameRow(
              type: EquipmentType.computer,
              brand: brand,
              model: model,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('gear-edit-model')),
        matching: find.byType(TextField),
      ),
      'per',
    );
    await tester.pumpAndSettle();
    expect(find.text('Perdix 2'), findsOneWidget);
    // The brand's transmitter is another type: not offered for a computer.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('gear-edit-model')),
        matching: find.byType(TextField),
      ),
      'sw',
    );
    await tester.pumpAndSettle();
    expect(find.text('Swift'), findsNothing);
  });
}
