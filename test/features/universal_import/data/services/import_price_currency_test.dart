import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/import_price_currency.dart';

void main() {
  bool asks(ImportEntityType type, Map<String, dynamic> item) =>
      hasPricesWithoutCurrency(
        ImportPayload(
          entities: {
            type: [item],
          },
        ),
      );

  bool splits(
    Map<String, dynamic> survivor,
    Map<String, dynamic> item, [
    String key = 'purchaseCurrency',
  ]) => splitsPriceFromCurrency(survivor, item, key);

  test('a price without a currency asks, whatever record holds it', () {
    expect(asks(ImportEntityType.equipment, {'purchasePrice': 200.0}), isTrue);
    expect(asks(ImportEntityType.serviceRecords, {'cost': 80.0}), isTrue);
    expect(asks(ImportEntityType.courses, {'cost': 450}), isTrue);
  });

  test('a blank currency counts as none', () {
    expect(
      asks(ImportEntityType.equipment, {
        'purchasePrice': 200.0,
        'purchaseCurrency': ' ',
      }),
      isTrue,
    );
  });

  test('a named currency does not ask', () {
    expect(
      asks(ImportEntityType.equipment, {
        'purchasePrice': 200.0,
        'purchaseCurrency': 'EUR',
      }),
      isFalse,
    );
    expect(
      asks(ImportEntityType.serviceRecords, {'cost': 80.0, 'currency': 'EUR'}),
      isFalse,
    );
    expect(
      asks(ImportEntityType.courses, {'cost': 450, 'costCurrency': 'EUR'}),
      isFalse,
    );
  });

  test('a currency is read from its code or its full name', () {
    expect(statedCurrency('EUR'), 'EUR');
    expect(statedCurrency(' eur '), 'EUR');
    expect(statedCurrency('Euro'), 'EUR');
    expect(statedCurrency('US Dollar'), 'USD');
    // A code outside the catalog, as the currency field accepts one.
    expect(statedCurrency('BTC'), 'BTC');
  });

  test('text that names no one currency counts as none', () {
    // A partial match would settle on the wrong one: the "zl" in SZL.
    for (final text in ['', '\u20AC', r'$', 'z\u0142', 'Dollar', 'Francs']) {
      expect(statedCurrency(text), isNull, reason: text);
    }
    expect(statedCurrency(null), isNull);
    expect(
      asks(ImportEntityType.equipment, {
        'purchasePrice': 200.0,
        'purchaseCurrency': '\u20AC',
      }),
      isTrue,
    );
  });

  test(
    'a sale price asks only when the file names no currency for the item',
    () {
      const sale = {'salePrice': 250.0};
      expect(asks(ImportEntityType.equipment, sale), isTrue);
      for (final key in ['saleCurrency', 'purchaseCurrency']) {
        expect(
          asks(ImportEntityType.equipment, {...sale, key: 'EUR'}),
          isFalse,
          reason: key,
        );
      }
      expect(splits(sale, {'salePrice': 90.0}, 'saleCurrency'), isTrue);
    },
  );

  test('no price, or a zero, does not ask', () {
    expect(asks(ImportEntityType.equipment, {'name': 'Fins'}), isFalse);
    expect(asks(ImportEntityType.equipment, {'purchasePrice': 0.0}), isFalse);
    expect(hasPricesWithoutCurrency(const ImportPayload(entities: {})), false);
  });

  test('one unnamed price among named ones is enough', () {
    expect(
      hasPricesWithoutCurrency(
        const ImportPayload(
          entities: {
            ImportEntityType.equipment: [
              {'purchasePrice': 1.0, 'purchaseCurrency': 'EUR'},
              {'purchasePrice': 2.0},
            ],
          },
        ),
      ),
      isTrue,
    );
  });

  test('a currency is only filled in together with its amount', () {
    expect(splits({'purchasePrice': 200.0}, {'purchasePrice': 180.0}), isTrue);
    expect(splits({'purchasePrice': 200.0}, {'name': 'Fins'}), isTrue);
    expect(splits({'cost': 80.0}, {'cost': 90.0}, 'costCurrency'), isTrue);
    expect(splits({'name': 'Fins'}, {'purchasePrice': 180.0}), isFalse);
    expect(
      splits({'purchasePrice': 200.0}, {'purchasePrice': 180.0}, 'brand'),
      isFalse,
    );
  });

  test('the same amount in both files may take the currency', () {
    expect(splits({'purchasePrice': 200.0}, {'purchasePrice': 200}), isFalse);
  });
}
