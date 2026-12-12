import 'package:intl/intl.dart';

import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/core/utils/currency_catalog.dart';

/// The preferred currencies a diver starts with, listed first in every
/// currency picker until they choose their own in Settings.
const List<String> kDefaultPreferredCurrencyCodes = [
  'USD',
  'EUR',
  'GBP',
  'CHF',
  'AUD',
  'CAD',
  'NZD',
  'JPY',
  'SEK',
  'NOK',
  'DKK',
  'PLN',
  'THB',
  'EGP',
  'MXN',
  'IDR',
  'PHP',
  'ZAR',
];

final RegExp _currencyCodePattern = RegExp(r'^[A-Z]{3}$');

/// [codes] trimmed and upper-cased, with anything that is not a three-letter
/// code and every repeat dropped. The first occurrence keeps its place.
List<String> normalizePreferredCurrencyCodes(Iterable<String> codes) {
  final seen = <String>{};
  return [
    for (final raw in codes)
      if (raw.trim().toUpperCase() case final code
          when _currencyCodePattern.hasMatch(code) && seen.add(code))
        code,
  ];
}

/// The [preferred] codes, with [currentCode] prepended when it is a real code
/// outside them. Free-text entry means a stored currency can be anything;
/// without this it would vanish from every picker that leads with the
/// preferred list, leaving the current value unselectable.
List<String> currencyCodesWith(
  String? currentCode, {
  List<String> preferred = kDefaultPreferredCurrencyCodes,
}) {
  final current = (currentCode ?? '').trim().toUpperCase();
  if (current.isEmpty || preferred.contains(current)) {
    return preferred;
  }
  return [current, ...preferred];
}

/// Every code a picker offers: [currencyCodesWith] first, then the rest of
/// the ISO 4217 catalog in code order.
List<String> allCurrencyCodesWith(
  String? currentCode, {
  List<String> preferred = kDefaultPreferredCurrencyCodes,
}) {
  final leading = currencyCodesWith(currentCode, preferred: preferred);
  final listed = leading.toSet();
  return [
    ...leading,
    for (final currency in kIsoCurrencies)
      if (!listed.contains(currency.code)) currency.code,
  ];
}

/// Whether [code] matches a search for [query]: by code or by English name,
/// ignoring case, Latin accents and apostrophes. A blank query matches
/// everything.
bool currencyMatchesQuery(String code, String query) {
  final needle = _foldCurrencySearch(query.trim());
  if (needle.isEmpty) return true;
  if (code.toLowerCase().contains(needle)) return true;
  final name = isoCurrencyName(code);
  return name != null && _foldCurrencySearch(name).contains(needle);
}

/// The currency code that [typed] text in a currency field stands for: a
/// catalog code in any case is itself, a name matching one catalog currency
/// is its code ("real" is BRL), and other three letters matching no name are
/// taken as a code outside the catalog. Null for blank text and for text
/// matching several currencies ("pound") or nothing a code could be.
String? resolveTypedCurrency(String typed) {
  final text = typed.trim();
  if (text.isEmpty) return null;
  final upper = text.toUpperCase();
  if (isoCurrencyName(upper) != null) return upper;
  final matches = [
    for (final currency in kIsoCurrencies)
      if (currencyMatchesQuery(currency.code, text)) currency.code,
  ];
  if (matches.length == 1) return matches.single;
  if (matches.isEmpty && _currencyCodePattern.hasMatch(upper)) return upper;
  return null;
}

/// [text] folded by [foldForSearch], without apostrophes or the ʻokina, so
/// "paanga" finds the Tongan paʻanga.
String _foldCurrencySearch(String text) =>
    foldForSearch(text).replaceAll(_apostrophes, '');

final _apostrophes = RegExp("['\u2019\u02BB]");

/// The symbol for [currencyCode] (e.g. 'EUR' -> '€'), falling back to the
/// upper-cased code itself for anything intl doesn't recognise (or an empty
/// string for a blank code).
String currencySymbol(String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  if (code.isEmpty) return '';
  try {
    return NumberFormat.simpleCurrency(name: code).currencySymbol;
  } catch (_) {
    return code;
  }
}

/// The currency that keeps each shared intl symbol bare. intl gives one
/// simple symbol to several currencies ("$" to USD, MXN, CAD, AUD and two
/// dozen more), so a list mixing them read as one currency (issue #5657).
const Map<String, String> _sharedSymbolOwners = {
  r'$': 'USD',
  '£': 'GBP',
  '¥': 'JPY',
  '\u20A9': 'KRW',
};

/// The symbol a currency takes in place of a symbol it shares, as CLDR's
/// English data writes it. A sharer with no entry here shows its code.
const Map<String, String> _prefixedSymbols = {
  'AUD': r'A$',
  'CAD': r'CA$',
  'HKD': r'HK$',
  'MXN': r'MX$',
  'NZD': r'NZ$',
  'XCD': r'EC$',
  'CNY': 'CN¥',
};

/// Every simple symbol intl gives to more than one currency.
const Set<String> _sharedSymbols = {
  r'$',
  '£',
  '¥',
  '\u20A9',
  'kr',
  'din',
  'Rs',
  'Rial',
  'Riyal',
  'Bs',
  'dh',
};

/// The symbol an amount in [currencyCode] stands beside when nothing else on
/// screen names the currency: intl's simple symbol when only that currency
/// uses it ('EUR' -> '€', 'USD' -> '$'), a country-prefixed one for another
/// currency sharing it ('MXN' -> 'MX$'), else the code ('SEK'). Falls back to
/// the upper-cased code for anything intl doesn't recognise, and an empty
/// string for a blank code.
String moneySymbol(String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  return _disambiguatedSymbol(code, currencySymbol(code));
}

/// [simple], intl's symbol for [code], kept when no other currency shares
/// it, else swapped for a country-prefixed symbol or the code.
String _disambiguatedSymbol(String code, String simple) {
  if (!_sharedSymbols.contains(simple)) return simple;
  if (_sharedSymbolOwners[simple] == code) return simple;
  return _prefixedSymbols[code] ?? code;
}

/// Formats [amount] in [currencyCode] with its [moneySymbol], so currencies
/// that share a symbol stay apart ("$20.00", "MX$20.00", "SEK 20.00").
/// [decimalDigits] overrides the currency's own precision. Falls back to
/// "CODE 12.34" for unrecognised codes.
String formatMoney(double amount, String currencyCode, {int? decimalDigits}) {
  final code = currencyCode.trim().toUpperCase();
  try {
    final simple = NumberFormat.simpleCurrency(name: code);
    final symbol = _disambiguatedSymbol(code, simple.currencySymbol);
    final formatted = NumberFormat.currency(
      name: code,
      symbol: symbol,
      decimalDigits: decimalDigits ?? simple.decimalDigits,
    ).format(amount);
    // A code written straight onto the digits ("SEK20.00") reads as one
    // token; CLDR puts a no-break space between them. A real symbol, even
    // one of letters ("R20.00"), stays flush as intl writes it.
    if (symbol.isEmpty || symbol != code) return formatted;
    return formatted.replaceFirst(
      RegExp('${RegExp.escape(symbol)}(?=\\p{Nd})', unicode: true),
      '$symbol\u00A0',
    );
  } catch (_) {
    final prefix = code.isEmpty ? '' : '$code ';
    return '$prefix${amount.toStringAsFixed(decimalDigits ?? 2)}';
  }
}

/// Formats [amount] as a plain localized number, with no currency symbol or
/// code - for a total that is already labeled with its currency elsewhere,
/// so the amount doesn't need to repeat it (and can't disagree with it: two
/// currencies can render the same symbol, e.g. USD and CAD both show '$').
/// Uses [currencyCode]'s own decimal precision (e.g. no decimals for JPY) so
/// it still matches formatMoney's per-record rows; falls back to two decimal
/// digits for unrecognised codes or locale data intl has no number symbols
/// for, the same degrade path as formatMoney.
String formatAmountOnly(double amount, String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  try {
    final decimalDigits = NumberFormat.simpleCurrency(name: code).decimalDigits;
    return NumberFormat.currency(
      symbol: '',
      decimalDigits: decimalDigits,
    ).format(amount).trim();
  } catch (_) {
    return amount.toStringAsFixed(2);
  }
}

/// An amount with the currency it is in, for a value that has to carry both
/// to where it is shown, such as a table cell. Sorts by amount, then by code,
/// so a column of prices still orders by size.
class MoneyAmount implements Comparable<MoneyAmount> {
  const MoneyAmount(this.amount, this.currency);

  final double amount;

  /// The ISO code as stored: may be blank or lowercase on legacy rows.
  final String currency;

  @override
  int compareTo(MoneyAmount other) {
    final byAmount = amount.compareTo(other.amount);
    return byAmount != 0 ? byAmount : currency.compareTo(other.currency);
  }

  @override
  bool operator ==(Object other) =>
      other is MoneyAmount &&
      other.amount == amount &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);

  @override
  String toString() => 'MoneyAmount($amount, $currency)';
}

/// [code] trimmed and upper-cased, or [fallback] when blank: legacy rows can
/// carry an empty or lowercase code, and each must land in one bucket.
String normalizeCurrencyCode(String code, {required String fallback}) {
  final trimmed = code.trim().toUpperCase();
  return trimmed.isEmpty ? fallback : trimmed;
}

/// Sums the amounts in [items] grouped by their currency, so a collection
/// priced in more than one currency is never added into a single misleading
/// figure.
///
/// [amountOf] returns null for items with no price (those are skipped), and a
/// blank [currencyOf] falls back to [fallbackCode] - legacy rows can carry an
/// empty code. Entries come back ordered by descending total, then by code, so
/// the display order is stable across rebuilds.
List<MapEntry<String, double>> sumByCurrency<T>(
  Iterable<T> items, {
  required double? Function(T item) amountOf,
  required String Function(T item) currencyOf,
  required String fallbackCode,
}) {
  final fallback = normalizeCurrencyCode(fallbackCode, fallback: '');
  final totals = <String, double>{};
  for (final item in items) {
    final amount = amountOf(item);
    if (amount == null) continue;
    final code = normalizeCurrencyCode(currencyOf(item), fallback: fallback);
    totals[code] = (totals[code] ?? 0) + amount;
  }
  final entries = totals.entries.toList()
    ..sort((a, b) {
      final byTotal = b.value.compareTo(a.value);
      return byTotal != 0 ? byTotal : a.key.compareTo(b.key);
    });
  return entries;
}
