import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';

/// How many spec values a browser row shows under a model's name.
const int kCatalogueRowSpecCount = 3;

final RegExp _leadingFigure = RegExp(r'^\s*(\d+(?:[.,]\d+)?)');

/// [value] as a number to sort and compare by, for a key of [def]'s kind:
/// a number as it is; a thickness or focal length, stored as text such as
/// "7/5" or "8-15", by its leading figure (7, 8), a comma read as a decimal
/// point. Null for any other kind, and for text with no leading figure.
double? catalogueMeasure(EquipmentAttributeDef def, Object? value) {
  switch (def.kind) {
    case AttributeKind.number:
      return value is num ? value.toDouble() : null;
    case AttributeKind.thickness:
    case AttributeKind.focalLength:
      if (value is num) return value.toDouble();
      if (value is! String) return null;
      final match = _leadingFigure.firstMatch(value);
      return match == null
          ? null
          : double.tryParse(match.group(1)!.replaceAll(',', '.'));
    default:
      return null;
  }
}

/// The keys of [type] the browser can sort by: the catalogue's keys of a
/// measurable kind that at least one record of [type] gives a figure for,
/// in [catalogueAttributeDefs] order.
List<EquipmentAttributeDef> catalogueSortDefs(
  EquipmentCatalogue catalogue,
  EquipmentType type,
) {
  final records = catalogue.recordsOfType(type);
  return [
    for (final def in catalogueAttributeDefs(type))
      if (records.any(
        (r) => catalogueMeasure(def, r.attributes[def.key]) != null,
      ))
        def,
  ];
}

/// What the browser lists: one [type], optionally one [maker] (by name or
/// alias) and [words] matched against maker and model names, sorted by
/// name or by the measurable key [sortKey].
class CatalogueBrowseQuery extends Equatable {
  const CatalogueBrowseQuery({
    required this.type,
    this.maker,
    this.words = '',
    this.sortKey,
    this.ascending = false,
  });

  final EquipmentType type;
  final String? maker;
  final String words;

  /// Null sorts by maker, then model.
  final String? sortKey;

  /// For [sortKey]: low to high instead of high to low.
  final bool ascending;

  CatalogueBrowseQuery copyWith({
    EquipmentType? type,
    String? maker,
    bool clearMaker = false,
    String? words,
    String? sortKey,
    bool clearSortKey = false,
    bool? ascending,
  }) => CatalogueBrowseQuery(
    type: type ?? this.type,
    maker: clearMaker ? null : maker ?? this.maker,
    words: words ?? this.words,
    sortKey: clearSortKey ? null : sortKey ?? this.sortKey,
    ascending: ascending ?? this.ascending,
  );

  @override
  List<Object?> get props => [type, maker, words, sortKey, ascending];
}

int _byName(EquipmentCatalogueRecord a, EquipmentCatalogueRecord b) {
  final maker = compareTextForSort(a.manufacturer, b.manufacturer);
  return maker != 0 ? maker : compareTextForSort(a.model, b.model);
}

final RegExp _whitespace = RegExp(r'\s+');

/// Whether each of [wordKeys] is in one of [record]'s names: "Bigblue
/// AL1200" finds the maker in one name and the model in another, where
/// the words as one key would be in neither.
bool _matchesWords(EquipmentCatalogueRecord record, List<String> wordKeys) {
  if (wordKeys.isEmpty) return true;
  final names = _namesOf(record).map(catalogueNameKey).toList();
  return wordKeys.every((word) => names.any((name) => name.contains(word)));
}

List<String> _namesOf(EquipmentCatalogueRecord record) => [
  record.manufacturer,
  ...record.manufacturerAliases,
  record.model,
  ...record.aliases,
];

/// The records of [query]'s type and maker, whatever its words.
Iterable<EquipmentCatalogueRecord> _ofTypeAndMaker(
  EquipmentCatalogue catalogue,
  CatalogueBrowseQuery query,
) {
  final makerKey = catalogueNameKey(query.maker ?? '');
  return catalogue
      .recordsOfType(query.type)
      .where(
        (record) =>
            makerKey.isEmpty ||
            [
              record.manufacturer,
              ...record.manufacturerAliases,
            ].any((name) => catalogueNameKey(name) == makerKey),
      );
}

/// The order [query] sorts by. Records without the sorted key's figure come
/// last, by name, whichever way the figures run.
Comparator<EquipmentCatalogueRecord> _orderOf(CatalogueBrowseQuery query) {
  final def = query.sortKey == null
      ? null
      : EquipmentAttributeCatalog.defFor(query.sortKey!);
  if (def == null) return _byName;
  double? measure(EquipmentCatalogueRecord r) =>
      catalogueMeasure(def, r.attributes[def.key]);
  return (a, b) {
    final x = measure(a);
    final y = measure(b);
    if (x == null || y == null) {
      if (x != null) return -1;
      if (y != null) return 1;
      return _byName(a, b);
    }
    final order = query.ascending ? x.compareTo(y) : y.compareTo(x);
    return order != 0 ? order : _byName(a, b);
  };
}

/// The records [query] lists, in its order ([_orderOf]).
List<EquipmentCatalogueRecord> browseCatalogue(
  EquipmentCatalogue catalogue,
  CatalogueBrowseQuery query,
) {
  final wordKeys = [
    for (final word in query.words.split(_whitespace))
      if (catalogueNameKey(word) case final key when key.isNotEmpty) key,
  ];
  return [
    for (final record in _ofTypeAndMaker(catalogue, query))
      if (_matchesWords(record, wordKeys)) record,
  ]..sort(_orderOf(query));
}

/// The records [query]'s words are a typo of, for when [browseCatalogue]
/// lists none (issue #5770): the fewest edits first, then in its order.
List<EquipmentCatalogueRecord> closestInCatalogue(
  EquipmentCatalogue catalogue,
  CatalogueBrowseQuery query,
) {
  final order = _orderOf(query);
  final found = [
    for (final record in _ofTypeAndMaker(catalogue, query))
      if (catalogueTypedEdits(query.words, _namesOf(record)) case final edits?)
        (record: record, edits: edits),
  ];
  return [
    for (final entry in found.sorted((a, b) {
      final byEdits = a.edits.compareTo(b.edits);
      return byEdits != 0 ? byEdits : order(a.record, b.record);
    }))
      entry.record,
  ];
}

/// The keys of [record]'s values a browser row shows: up to
/// [kCatalogueRowSpecCount], [sortKey] first when the record has it, then
/// in [catalogueAttributeDefs] order.
List<String> catalogueRowSpecKeys(
  EquipmentCatalogueRecord record, {
  String? sortKey,
}) {
  final keys = [
    if (sortKey != null && record.attributes.containsKey(sortKey)) sortKey,
    for (final def in catalogueAttributeDefs(record.type))
      if (def.key != sortKey && record.attributes.containsKey(def.key)) def.key,
  ];
  return keys.take(kCatalogueRowSpecCount).toList();
}
