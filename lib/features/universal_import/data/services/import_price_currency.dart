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
      if (statedCurrency(item[currencyKey]) == null) return true;
    }
  }
  return false;
}

/// The currency an imported [value] names, or null when it is missing or
/// blank.
String? statedCurrency(Object? value) {
  final code = value is String ? value.trim() : '';
  return code.isEmpty ? null : code;
}

/// Whether filling [key] of [survivor] from another file's record of the
/// same item would pair one file's amount with the other's currency.
bool splitsPriceFromCurrency(Map<String, dynamic> survivor, String key) =>
    _priceFields.values.any(
      (fields) => fields.$2 == key && survivor[fields.$1] != null,
    );

/// The currencies [survivor] names without an amount where [item], another
/// file's record of the same item, brings one. Alone they say nothing, and
/// kept they would label the other file's amount.
Set<String> currenciesReplacedBy(
  Map<String, dynamic> survivor,
  Map<String, dynamic> item,
) => {
  for (final (amountKey, currencyKey) in _priceFields.values)
    if (survivor[amountKey] == null &&
        item[amountKey] != null &&
        survivor[currencyKey] != null)
      currencyKey,
};
