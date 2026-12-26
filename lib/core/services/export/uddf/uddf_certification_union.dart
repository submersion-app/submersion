import 'package:submersion/core/constants/enums.dart';

/// The text two parsed cards' agencies are compared by.
///
/// A parser hands over a built-in agency as the enum or as the file's own
/// text, depending on the format, so both forms of one agency give one key.
String certificationAgencyKey(Object? agency) => switch (agency) {
  final CertificationAgency a => a.name.toLowerCase(),
  final String s => s.trim().toLowerCase(),
  _ => '',
};

/// The cards of [first] and [second] together, as new maps where they meet.
///
/// A card both lists hold is kept once, in [first]'s wording, with the fields
/// only [second] fills added (issue #6150). Cards within one list are never
/// compared with each other: a renewal is a card of its own.
List<Map<String, dynamic>> unionCertificationCards(
  List<Map<String, dynamic>> first,
  List<Map<String, dynamic>> second,
) {
  final out = [...first];
  final unmatched = [for (var i = 0; i < first.length; i++) i];
  for (final card in second) {
    final match = unmatched.where((i) => _sameCard(out[i], card)).firstOrNull;
    if (match == null) {
      out.add(card);
      continue;
    }
    unmatched.remove(match);
    out[match] = {
      ...card,
      for (final MapEntry(:key, :value) in out[match].entries)
        if (value != null && value != '') key: value,
    };
  }
  return out;
}

/// Whether both maps describe one card: the same title and agency, and no
/// number or issue date that says otherwise.
bool _sameCard(Map<String, dynamic> a, Map<String, dynamic> b) {
  String name(Map<String, dynamic> card) =>
      (card['name'] as String? ?? '').trim().toLowerCase();
  bool differ(String field) =>
      a[field] != null && b[field] != null && a[field] != b[field];
  return name(a) == name(b) &&
      certificationAgencyKey(a['agency']) ==
          certificationAgencyKey(b['agency']) &&
      !differ('cardNumber') &&
      !differ('issueDate');
}
