import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';

/// Where each kind of record keeps an amount and the currency it is in.
const _priceFields = {
  ImportEntityType.equipment: ('purchasePrice', 'purchaseCurrency'),
  ImportEntityType.serviceRecords: ('cost', 'currency'),
  ImportEntityType.courses: ('cost', 'costCurrency'),
};

/// Whether [payload] holds an amount whose currency the file does not name
/// (issue #6235), so the import has to assume one.
///
/// A zero says nothing about money in any currency and does not count.
bool hasPricesWithoutCurrency(ImportPayload payload) {
  for (final MapEntry(key: type, value: (amountKey, currencyKey))
      in _priceFields.entries) {
    for (final item in payload.entitiesOf(type)) {
      final amount = item[amountKey];
      if (amount is! num || amount == 0) continue;
      final currency = item[currencyKey];
      if (currency is! String || currency.trim().isEmpty) return true;
    }
  }
  return false;
}
