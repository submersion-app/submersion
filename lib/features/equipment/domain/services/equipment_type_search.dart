import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_synonyms.dart';

final RegExp _spaces = RegExp(r'\s+');

/// [text] folded as the alphabetical sort folds it, runs of whitespace made
/// one space, so "  Cylinder   Band" and "cylinder band" compare equal.
String _fold(String text) => textSortKey(text).replaceAll(_spaces, ' ');

/// The types the type picker's search finds for [query] (#5248).
///
/// A type matches when the folded query occurs anywhere in its localized
/// [label], or starts a word of its [englishLabel] or one of its
/// [kEquipmentTypeSynonyms], ignoring case and accents. The other-language
/// terms only match at a word's start, so a German "lamp" does not find
/// "Arm / Klemme" through "Clamp". The label itself keeps inner matches, for
/// compounds such as German "Videolampe", even where it is the English name,
/// so in English "lamp" does list "Arm / Clamp", last. Types where a word
/// starts with the query
/// come first, then those whose label only contains it; each run is
/// alphabetical by [label]. A blank query finds nothing: the picker browses
/// by group then.
List<EquipmentType> searchEquipmentTypes(
  String query, {
  required String Function(EquipmentType type) label,
  required String Function(EquipmentType type) englishLabel,
}) {
  final needle = _fold(query);
  if (needle.isEmpty) return const [];

  final wordStart = <EquipmentType>[];
  final inner = <EquipmentType>[];
  for (final type in EquipmentType.values) {
    final name = _fold(label(type));
    final aliases = [
      _fold(englishLabel(type)),
      for (final synonym in kEquipmentTypeSynonyms[type] ?? const <String>[])
        _fold(synonym),
    ];
    if ([name, ...aliases].any((h) => _startsAWord(h, needle))) {
      wordStart.add(type);
    } else if (name.contains(needle)) {
      inner.add(type);
    }
  }
  final byLabel = equipmentTypeLabelComparator(label);
  return [...wordStart..sort(byLabel), ...inner..sort(byLabel)];
}

/// Whether [needle] occurs in [haystack] at its start or right after a
/// character that is not a letter or digit ("Video Light", "Tray / Handle").
bool _startsAWord(String haystack, String needle) {
  var from = haystack.indexOf(needle);
  while (from != -1) {
    if (from == 0 || !_isWordChar(haystack.codeUnitAt(from - 1))) return true;
    from = haystack.indexOf(needle, from + 1);
  }
  return false;
}

bool _isWordChar(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    unit > 0x7F;
