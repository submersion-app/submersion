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

  const brandKey = ValueKey('gear-edit-brand');
  const modelKey = ValueKey('gear-edit-model');
  const browseKey = ValueKey('gear-catalogue-browse');

  /// The row in a pane [width] wide, its fields filled and the catalogue
  /// button shown. Pumped again with another width, it is the same row.
  Future<void> pumpRow(
    WidgetTester tester, {
    required double width,
    required TextEditingController brand,
    required TextEditingController model,
    double textScale = 1,
    bool browse = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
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
            body: MediaQuery.withClampedTextScaling(
              minScaleFactor: textScale,
              maxScaleFactor: textScale,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: GearCatalogueNameRow(
                    type: EquipmentType.computer,
                    brand: brand,
                    model: model,
                    onBrowse: browse ? () {} : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('layout by width (issue #6388)', () {
    late TextEditingController brand;
    late TextEditingController model;

    setUp(() {
      brand = TextEditingController(text: 'Example Diving');
      model = TextEditingController(text: 'Explorer Pro 300');
    });
    tearDown(() {
      brand.dispose();
      model.dispose();
    });

    testWidgets('stacks the fields on a phone, the button by the model', (
      tester,
    ) async {
      await pumpRow(tester, width: 288, brand: brand, model: model);

      final brandBox = tester.getRect(find.byKey(brandKey));
      final modelBox = tester.getRect(find.byKey(modelKey));
      final button = tester.getRect(find.byKey(browseKey));
      expect(brandBox.width, 288);
      expect(modelBox.top, greaterThan(brandBox.bottom));
      expect(modelBox.left, brandBox.left);
      expect(button.left, greaterThanOrEqualTo(modelBox.right));
      expect(button.right, 288);
      expect(button.center.dy, inInclusiveRange(modelBox.top, modelBox.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('gives the model the full width without the button', (
      tester,
    ) async {
      await pumpRow(
        tester,
        width: 288,
        brand: brand,
        model: model,
        browse: false,
      );

      expect(find.byKey(browseKey), findsNothing);
      expect(tester.getSize(find.byKey(modelKey)).width, 288);
    });

    testWidgets('keeps the fields side by side where there is room', (
      tester,
    ) async {
      await pumpRow(
        tester,
        width: kGearNameRowTwoColumnMinWidth,
        brand: brand,
        model: model,
      );

      final brandBox = tester.getRect(find.byKey(brandKey));
      final modelBox = tester.getRect(find.byKey(modelKey));
      expect(modelBox.top, brandBox.top);
      expect(modelBox.width, brandBox.width);
      expect(modelBox.left, greaterThan(brandBox.right));
      // No narrower than a field stacked on a phone.
      expect(modelBox.width, greaterThanOrEqualTo(288));
    });

    testWidgets('stacks the fields just below that width', (tester) async {
      await pumpRow(
        tester,
        width: kGearNameRowTwoColumnMinWidth - 1,
        brand: brand,
        model: model,
      );

      expect(
        tester.getTopLeft(find.byKey(modelKey)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(brandKey)).dy),
      );
    });

    testWidgets('stacks sooner with larger text', (tester) async {
      await pumpRow(
        tester,
        width: 800,
        brand: brand,
        model: model,
        textScale: 2,
      );

      expect(
        tester.getTopLeft(find.byKey(modelKey)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(brandKey)).dy),
      );
    });

    testWidgets('keeps focus and text when the width changes', (tester) async {
      await pumpRow(tester, width: 288, brand: brand, model: model);
      final field = find.descendant(
        of: find.byKey(modelKey),
        matching: find.byType(EditableText),
      );
      await tester.tap(field);
      await tester.pumpAndSettle();
      final focus = tester.widget<EditableText>(field).focusNode;
      expect(focus.hasFocus, isTrue);

      await pumpRow(tester, width: 800, brand: brand, model: model);

      expect(tester.widget<EditableText>(field).focusNode, same(focus));
      expect(focus.hasFocus, isTrue);
      expect(find.text('Explorer Pro 300'), findsOneWidget);
    });
  });
}
