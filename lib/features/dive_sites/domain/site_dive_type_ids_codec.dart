import 'dart:convert';

/// The stored form of a site's own dive type list (`dive_sites.dive_type_ids`,
/// issue #2026): a JSON array of dive type ids. Null means the site follows
/// its types; an empty list means it adds no dive types.
String? encodeSiteDiveTypeIds(List<String>? ids) =>
    ids == null ? null : jsonEncode(ids);

/// Reads [stored] back. Text that is not a JSON array reads as null, so a
/// damaged value makes the site follow its types rather than add nothing.
List<String>? decodeSiteDiveTypeIds(String? stored) {
  if (stored == null || stored.isEmpty) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(stored);
  } on FormatException {
    return null;
  }
  if (decoded is! List) return null;
  return [
    for (final id in decoded)
      if (id is String) id,
  ];
}
