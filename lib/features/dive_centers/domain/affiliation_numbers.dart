import 'dart:convert';

// The number an agency gives a dive center, by affiliation (issue #5661):
// `{'SSI': '810100'}` for "SSI Dive Center #810100". A key is spelled as in
// the center's affiliations.

/// The numbers in [stored], the JSON object [encodeAffiliationNumbers]
/// writes. Anything that is not such an object reads as no numbers, so a
/// center with a damaged value still opens.
Map<String, String> parseAffiliationNumbers(String? stored) {
  if (stored == null || stored.isEmpty) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(stored);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map<String, dynamic>) return const {};
  return Map.unmodifiable({
    for (final MapEntry(:key, :value) in decoded.entries)
      if (value is String || value is num) key: '$value',
  });
}

/// [numbers] as stored in one text column, or null when there are none.
String? encodeAffiliationNumbers(Map<String, String> numbers) =>
    numbers.isEmpty ? null : jsonEncode(numbers);

/// [number] without the spaces around it or the `#` a diver may copy in
/// front of it: the center's page adds its own.
String cleanAffiliationNumber(String number) =>
    number.trim().replaceFirst(RegExp(r'^#+\s*'), '');

/// [affiliation] with its [number], such as "SSI #810100", or its name
/// alone when the number is blank.
String affiliationWithNumber(String affiliation, String number) {
  final clean = cleanAffiliationNumber(number);
  return clean.isEmpty ? affiliation : '$affiliation #$clean';
}

/// [numbers] as they are saved: each cleaned, and only those that are not
/// blank and belong to one of [affiliations].
Map<String, String> cleanAffiliationNumbers(
  Map<String, String> numbers,
  List<String> affiliations,
) => Map.unmodifiable({
  for (final MapEntry(:key, :value) in numbers.entries)
    if (affiliations.contains(key) && cleanAffiliationNumber(value).isNotEmpty)
      key: cleanAffiliationNumber(value),
});
