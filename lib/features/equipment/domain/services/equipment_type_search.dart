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
/// A type matches when the folded query occurs in its localized [label], its
/// [englishLabel] or one of its [kEquipmentTypeSynonyms], ignoring case and
/// accents. Types where one of those has a word starting with the query come
/// first, then those that only contain it; each run is alphabetical by
/// [label]. A blank query finds nothing: the picker browses by group then.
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
    final haystacks = [
      _fold(label(type)),
      _fold(englishLabel(type)),
      for (final synonym in kEquipmentTypeSynonyms[type] ?? const <String>[])
        _fold(synonym),
    ];
    if (haystacks.any((h) => _startsAWord(h, needle))) {
      wordStart.add(type);
    } else if (haystacks.any((h) => h.contains(needle))) {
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
