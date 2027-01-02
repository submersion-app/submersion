import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/currency_catalog.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';

/// Where each kind of record keeps its amounts and the currency each is in.
const _priceFields = [
  (ImportEntityType.equipment, 'purchasePrice', 'purchaseCurrency'),
  (ImportEntityType.equipment, 'salePrice', 'saleCurrency'),
  (ImportEntityType.serviceRecords, 'cost', 'currency'),
  (ImportEntityType.courses, 'cost', 'costCurrency'),
];

/// Whether [payload] holds an amount whose currency the file does not name
/// (issue #6235), so the import has to assume one.
bool hasPricesWithoutCurrency(ImportPayload payload) {
  for (final (type, amountKey, currencyKey) in _priceFields) {
    for (final item in payload.entitiesOf(type)) {
      if (!isPrice(item[amountKey])) continue;
      // A sale price without a currency is in the item's purchase currency.
      final named =
          statedCurrency(item[currencyKey]) ??
          (amountKey == 'salePrice'
              ? statedCurrency(item['purchaseCurrency'])
              : null);
      if (named == null) return true;
    }
  }
  return false;
}

/// Whether an imported [amount] is money, so that its currency matters. A
/// zero says nothing about money in any currency and does not count.
bool isPrice(Object? amount) => amount is num && amount != 0;

/// The code of the currency an imported [value] names, or null when it is
/// missing or does not settle on one, so the import can ask.
///
/// Files write codes, but also names and symbols. Three letters are read as
/// the app's own currency field reads them. Longer text has to be a
/// currency's full name: a partial match would pick a wrong one silently,
/// and a symbol such as "$" belongs to several.
String? statedCurrency(Object? value) {
  final text = value is String ? value.trim() : '';
  if (text.length == 3) return resolveTypedCurrency(text);
  final name = foldForSearch(text);
  for (final currency in kIsoCurrencies) {
    if (foldForSearch(currency.name) == name) return currency.code;
  }
  return null;
}

/// Whether filling [key] of [survivor] from [item], another file's record
/// of the same item, would pair one file's amount with the other's
/// currency. Equal amounts are one price, so its currency may come from
/// either file.
bool splitsPriceFromCurrency(
  Map<String, dynamic> survivor,
  Map<String, dynamic> item,
  String key,
) => _priceFields.any(
  (fields) =>
      fields.$3 == key &&
      survivor[fields.$2] != null &&
      survivor[fields.$2] != item[fields.$2],
);

/// The currencies of [survivor] that must not label the amount [item],
/// another file's record of the same item, brings: one named without an
/// amount, which alone says nothing, and text naming no currency beside an
/// equal amount, which would hide the one [item] names.
Set<String> currenciesReplacedBy(
  Map<String, dynamic> survivor,
  Map<String, dynamic> item,
) => {
  for (final (_, amountKey, currencyKey) in _priceFields)
    if (item[amountKey] != null &&
        survivor[currencyKey] != null &&
        (survivor[amountKey] == null ||
            (survivor[amountKey] == item[amountKey] &&
                statedCurrency(survivor[currencyKey]) == null)))
      currencyKey,
};
