import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The words of a gear name as the catalogue compares them: runs of letters
/// and digits, case folded, with a plus sign read as the word "plus", as
/// [catalogueNameKey] reads it ("Puck Pro +" is "puck", "pro", "plus").
List<String> catalogueNameWords(String value) => value
    .toLowerCase()
    .replaceAll('+', ' plus ')
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((word) => word.isNotEmpty)
    .toList();

/// Whether one model name holds every word of the other as a whole word
/// (issue #5196): "MTX-R" and "MTX-R 2nd stage" match, "Mk 2" and "Mk 25"
/// do not. A name with no words matches nothing.
bool catalogueExtraWordsMatch(String a, String b) {
  final first = catalogueNameWords(a);
  final second = catalogueNameWords(b);
  if (first.isEmpty || second.isEmpty) return false;
  final (shorter, longer) = first.length <= second.length
      ? (first, second.toSet())
      : (second, first.toSet());
  return shorter.every(longer.contains);
}

/// Whether [item]'s brand and model name [record]: the same type, a brand
/// that is the record's maker by name or alias, and a model that is the
/// record's model or an alias, exactly or with extra words
/// ([catalogueExtraWordsMatch]). Either may hold a typo (issue #5770,
/// [catalogueClosestMaker], [catalogueModelTypoEdits]). A link stays live
/// while this holds, so a link the diver made from a near miss keeps the
/// diver's own text.
///
/// Names that are exactly another model of [catalogue] name that one
/// instead: "XTX50" is the XTX50, not the XTX50 Nitrox it shares a word
/// with. So does a typo nearer another of the maker's models, unless the
/// diver said that one is not the item.
bool catalogueNamesRecord(
  EquipmentItem item,
  EquipmentCatalogueRecord record,
  EquipmentCatalogue catalogue,
) {
  final brand = item.brand;
  final model = item.model;
  if (item.type != record.type || brand == null || model == null) return false;
  final maker = catalogueClosestMaker(catalogue, item.type, brand) ?? brand;
  final exact = catalogue.resolve(item.type, maker, model);
  if (exact != null && exact.id != record.id) return false;
  final makerKey = catalogueNameKey(maker);
  final isMaker =
      makerKey.isNotEmpty &&
      [
        record.manufacturer,
        ...record.manufacturerAliases,
      ].any((name) => catalogueNameKey(name) == makerKey);
  if (!isMaker) return false;
  final modelKey = catalogueNameKey(model);
  final names = [record.model, ...record.aliases];
  final isNamed = names.any(
    (name) =>
        (modelKey.isNotEmpty && catalogueNameKey(name) == modelKey) ||
        catalogueExtraWordsMatch(model, name),
  );
  if (isNamed) return true;
  final edits = catalogueModelTypoEdits(model, names);
  if (edits == null) return false;
  bool isNearer(EquipmentCatalogueRecord other) {
    if (item.catalogueAnswers.notSame.contains(other.id)) return false;
    final others = catalogueModelTypoEdits(model, [
      other.model,
      ...other.aliases,
    ]);
    return others != null && others < edits;
  }

  return !catalogue.models(item.type, maker).any(isNearer);
}
