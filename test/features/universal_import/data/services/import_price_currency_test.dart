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
    expect(
      splitsPriceFromCurrency({'purchasePrice': 200.0}, 'purchaseCurrency'),
      isTrue,
    );
    expect(splitsPriceFromCurrency({'cost': 80.0}, 'costCurrency'), isTrue);
    expect(
      splitsPriceFromCurrency({'name': 'Fins'}, 'purchaseCurrency'),
      false,
    );
    expect(splitsPriceFromCurrency({'purchasePrice': 200.0}, 'brand'), false);
  });
}
