import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion_url.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/marine_life/domain/services/species_suggestion_url.dart'
    show speciesSuggestionMaxUrlLength;

EquipmentAttribute _attr(String key, {String? text, double? number}) =>
    EquipmentAttribute(
      id: key,
      equipmentId: 'e1',
      key: key,
      valueText: text,
      valueNum: number,
    );

void main() {
  final correction = CatalogueCorrection(
    recordId: 'bigblue-al1200np',
    maker: 'Bigblue',
    model: 'AL1200NP',
    type: EquipmentType.light,
    fieldLabel: 'Lumens',
    fieldKey: 'lumens',
    current: '1200',
    suggested: '1250',
    source: 'https://bigblue.example/al1200np',
    note: 'Page updated in 2026.',
    catalogueDate: DateTime.utc(2026, 11, 30),
  );

  group('buildCatalogueCorrectionUrl', () {
    test('fills the correction form in the catalogue repository', () {
      final uri = buildCatalogueCorrectionUrl(
        correction: correction,
        locale: 'en',
        appVersion: '1.8.8 (1)',
      );
      expect(uri.host, 'github.com');
      expect(uri.path, '/submersion-app/equipment-catalogue/issues/new');
      expect(uri.queryParameters, {
        'template': 'catalogue-correction.yml',
        'title': 'Correction: Bigblue AL1200NP',
        'record_id': 'bigblue-al1200np',
        'record': 'Bigblue AL1200NP (light)',
        'field': 'Lumens (lumens)',
        'current': '1200',
        'suggested': '1250',
        'source': 'https://bigblue.example/al1200np',
        'note': 'Page updated in 2026.',
        'catalogue_date': '2026-11-30',
        'app_version': '1.8.8 (1)',
        'locale': 'en',
      });
    });

    test('leaves out blank optional fields', () {
      final uri = buildCatalogueCorrectionUrl(
        correction: correction.copyWith(source: '  ', note: ''),
        locale: 'de',
        appVersion: 'unknown',
      );
      expect(uri.queryParameters.containsKey('source'), isFalse);
      expect(uri.queryParameters.containsKey('note'), isFalse);
    });

    test('fits a correction to the link, and the link is the fitted one '
        '(Copilot)', () {
      final long = correction.copyWith(note: '漢' * 2000);
      final fitted = fitCatalogueCorrection(
        long,
        locale: 'en',
        appVersion: '1',
      );
      expect(fitted.note!.length, lessThan(2000));
      expect(fitted.note, startsWith('漢'));
      expect(
        buildCatalogueCorrectionUrl(
          correction: fitted,
          locale: 'en',
          appVersion: '1',
        ),
        buildCatalogueCorrectionUrl(
          correction: long,
          locale: 'en',
          appVersion: '1',
        ),
      );
    });

    test('leaves out a blank current value (code review)', () {
      final uri = buildCatalogueCorrectionUrl(
        correction: correction.copyWith(
          fieldLabel: 'Something else',
          fieldKey: 'other',
          current: '',
        ),
        locale: 'en',
        appVersion: '1',
      );
      expect(uri.queryParameters.containsKey('current'), isFalse);
      expect(uri.queryParameters['suggested'], '1250');
    });

    test('trims a long note first and keeps the record whole', () {
      final uri = buildCatalogueCorrectionUrl(
        correction: correction.copyWith(note: 'x' * 20000),
        locale: 'en',
        appVersion: '1',
      );
      expect(uri.toString().length, lessThanOrEqualTo(8000));
      expect(uri.queryParameters['record'], 'Bigblue AL1200NP (light)');
      expect(uri.queryParameters['suggested'], '1250');
    });
  });

  const newModel = CatalogueNewModel(
    maker: 'Kraken Sports',
    model: 'Hydra 3000',
    type: EquipmentType.light,
    specLines: ['Lumens: 3000', 'Depth rating: 100 m'],
    source: 'https://kraken.example/hydra-3000',
  );

  group('buildCatalogueNewModelUrl', () {
    test('fills the new-model form', () {
      final uri = buildCatalogueNewModelUrl(
        model: newModel,
        locale: 'en',
        appVersion: '1.8.8 (1)',
      );
      expect(uri.path, '/submersion-app/equipment-catalogue/issues/new');
      expect(uri.queryParameters, {
        'template': 'new-model.yml',
        'title': 'New model: Kraken Sports Hydra 3000',
        'maker': 'Kraken Sports',
        'model': 'Hydra 3000',
        'type': 'Light (light)',
        'specs': 'Lumens: 3000\nDepth rating: 100 m',
        'source': 'https://kraken.example/hydra-3000',
        'app_version': '1.8.8 (1)',
        'locale': 'en',
      });
    });

    test('fits the limit and keeps maker and model whole', () {
      final uri = buildCatalogueNewModelUrl(
        model: newModel.copyWith(
          note: 'n' * 9000,
          specLines: ['Lumens: ${'9' * 9000}'],
        ),
        locale: 'en',
        appVersion: '1',
      );
      expect(uri.toString().length, lessThanOrEqualTo(8000));
      expect(uri.queryParameters['maker'], 'Kraken Sports');
      expect(uri.queryParameters['model'], 'Hydra 3000');
    });

    test('fits a new model, specs back as lines (Copilot)', () {
      final long = newModel.copyWith(
        specLines: ['Lumens: 3000', 'Material: ${'漢' * 1500}'],
      );
      final fitted = fitCatalogueNewModel(long, locale: 'en', appVersion: '1');
      expect(fitted.specLines.first, 'Lumens: 3000');
      expect(fitted.specLines.join('\n').length, lessThan(1520));
      expect(fitted.maker, 'Kraken Sports');
      expect(
        buildCatalogueNewModelUrl(model: fitted, locale: 'en', appVersion: '1'),
        buildCatalogueNewModelUrl(model: long, locale: 'en', appVersion: '1'),
      );
    });

    test('stays within the shared limit constant', () {
      expect(speciesSuggestionMaxUrlLength, 8000);
    });
  });

  group('newModelSpecLines', () {
    test('lists only the catalogue keys of the item type', () {
      final item = EquipmentItem(
        id: 'e1',
        name: 'Primary',
        type: EquipmentType.light,
        brand: 'Kraken Sports',
        model: 'Hydra 3000',
        attributes: [
          _attr('identifier', text: 'Light A'),
          _attr('size', text: 'L'),
          _attr('purchase_price', number: 899),
          _attr('lumens', number: 3000),
        ],
      );
      final lines = newModelSpecLines(
        item,
        label: (key) => key == 'lumens' ? 'Lumens' : key,
        shown: (attr) => attr.valueNum!.toStringAsFixed(0),
      );
      expect(lines, ['Lumens: 3000']);
    });

    test('lists nothing of a fill card: its fills are its own (#6093)', () {
      final card = EquipmentItem(
        id: 'c1',
        name: 'Reef Divers card',
        type: EquipmentType.fillCard,
        brand: 'Reef Divers',
        attributes: [
          _attr('fill_capacity', number: 10),
          _attr('fill_gas_kind', text: 'nitrox'),
          _attr('other_fills_used', number: 3),
        ],
      );
      final lines = newModelSpecLines(
        card,
        label: (key) => key,
        shown: (attr) => attr.valueText ?? '${attr.valueNum}',
      );
      expect(lines, isEmpty);
    });
  });
}
