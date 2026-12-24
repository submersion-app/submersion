import 'package:collection/collection.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Which section of the review list a pairing sits in (issue #5196).
enum GearPairKind {
  /// The brand and model name the record exactly; ticked by default.
  sameModel,

  /// A near miss (extra words, a typo, or no brand); unticked by default.
  checkThese,

  /// A linked item whose record changed a value the diver holds since they
  /// last saw it (issue #5218), whatever gaps it also has. Ticked by
  /// default when one of its fields starts ticked.
  updated,
}

/// One existing gear item and the catalogue record it pairs with.
class GearCataloguePair {
  const GearCataloguePair({
    required this.item,
    required this.record,
    required this.kind,
    required this.offer,
    this.firstStages = const [],
  });

  final EquipmentItem item;
  final EquipmentCatalogueRecord record;
  final GearPairKind kind;
  final CatalogueOffer offer;

  /// The first stages a regulator set was made of when it was paired (issue
  /// #5807). Empty for any other item.
  final List<EquipmentItem> firstStages;

  /// The one first stage [offer] compares with and applying it writes to,
  /// or null when the item's own values are.
  EquipmentItem? get firstStage => firstStageFor(record, firstStages);

  /// The item, the record, the fields offered ticked and each update with
  /// its new value. A record that later offers more, or changes a value
  /// again, makes a new key, so a dismissed notice comes back.
  String get key {
    final fields = [
      for (final row in offer.rows)
        if (row.startTicked && !row.isUpdate) row.fieldName,
    ]..sort();
    final updates = [
      for (final row in offer.updates) '${row.fieldName}=${row.recordValue}',
    ]..sort();
    final base = '${item.id}|${record.id}|${fields.join(',')}';
    return updates.isEmpty ? base : '$base|${updates.join(',')}';
  }
}

/// Every item in [items] the catalogue can add to, sorted by item name.
///
/// An unlinked item pairs with the one record its brand and model name
/// exactly (Same model), or else with a near miss (Check these): the same
/// maker and a model with a typo (the nearest, issue #5770) or else with
/// extra words (the record sharing the most words; a tie offers nothing),
/// where a brand that is itself a typo stands for its maker;
/// or, with no brand, the one record of the type whose model or alias is
/// its model (or its name). A linked item pairs
/// only with its own record, while its names still name it and the record
/// has a value for a field the item has empty (Same model), or has changed
/// a value the item holds since the diver last saw it (Updated, issue
/// #5218). Records the diver said are not the item are never offered.
///
/// [firstStages] holds each regulator set's first stages, by its id: what
/// the set has is then theirs (issue #5807, [offerForGear]).
List<GearCataloguePair> findGearCataloguePairs(
  List<EquipmentItem> items,
  EquipmentCatalogue catalogue, {
  Map<String, List<EquipmentItem>> firstStages = const {},
}) {
  final pairs = [
    for (final item in items)
      ?_pairFor(item, catalogue, firstStages[item.id] ?? const []),
  ];
  return pairs.sorted((a, b) {
    final byName = compareTextForSort(a.item.name, b.item.name);
    return byName != 0 ? byName : a.item.id.compareTo(b.item.id);
  });
}

GearCataloguePair? _pairFor(
  EquipmentItem item,
  EquipmentCatalogue catalogue,
  List<EquipmentItem> firstStages,
) {
  final linked = item.catalogueId;
  if (linked != null) {
    final record = catalogue.byId(linked);
    if (record == null ||
        item.catalogueAnswers.notSame.contains(record.id) ||
        !catalogueNamesRecord(item, record, catalogue)) {
      return null;
    }
    final offer = offerForGear(
      item,
      record,
      firstStages: firstStages,
      catalogueDate: catalogue.generatedAt,
    );
    if (offer.tickedByDefault == 0 && !offer.hasUpdates) return null;
    return GearCataloguePair(
      item: item,
      record: record,
      kind: offer.hasUpdates ? GearPairKind.updated : GearPairKind.sameModel,
      offer: offer,
      firstStages: firstStages,
    );
  }
  final match = _match(item, catalogue);
  if (match == null) return null;
  return GearCataloguePair(
    item: item,
    record: match.record,
    kind: match.kind,
    offer: offerForGear(
      item,
      match.record,
      firstStages: firstStages,
      catalogueDate: catalogue.generatedAt,
      misspelled: match.misspelled,
    ),
    firstStages: firstStages,
  );
}

/// The record an unlinked item pairs with, and which of the item's names
/// (`brand`, `model`) are misspelled.
typedef _Match = ({
  EquipmentCatalogueRecord record,
  GearPairKind kind,
  Set<String> misspelled,
});

_Match? _match(EquipmentItem item, EquipmentCatalogue catalogue) {
  final notSame = item.catalogueAnswers.notSame;
  final brand = catalogueComparableText(item.brand);
  final model = catalogueComparableText(item.model);
  _Match near(
    EquipmentCatalogueRecord record, [
    Set<String> typos = const {},
  ]) => (record: record, kind: GearPairKind.checkThese, misspelled: typos);
  if (brand == null) {
    final found = [
      for (final record in catalogue.recordsNamed(
        item.type,
        model ?? item.name,
      ))
        if (!notSame.contains(record.id)) record,
    ];
    return found.length == 1 ? near(found.single) : null;
  }
  if (model == null) return null;
  final closest = catalogueClosestMaker(catalogue, item.type, brand);
  final maker = closest ?? brand;
  final brandTypo = {if (closest != null) 'brand'};
  final exact = catalogue.resolve(item.type, maker, model);
  if (exact != null && !notSame.contains(exact.id)) {
    return closest == null
        ? (record: exact, kind: GearPairKind.sameModel, misspelled: const {})
        : near(exact, brandTypo);
  }
  final models = catalogue.models(item.type, maker);
  final records = [
    for (final record in models)
      if (!notSame.contains(record.id)) record,
  ];
  // A typo goes before extra words, whose rule would take the misspelled
  // word for an extra one: "BZ420X Heatd" is the BZ420X Heated, not the
  // BZ420X. The names of a record the diver rejected are no typo of another.
  if (exact == null && !_isWithinAName(model, models)) {
    if (_nearestSpelling(model, records) case final record?) {
      return near(record, {...brandTypo, 'model'});
    }
  }
  if (_mostSharedWords(model, records) case final record?) {
    return near(record, brandTypo);
  }
  return null;
}

/// Whether one of [models] has every word of [model] in its name, so that
/// [model] is spelled right and only leaves words out: "Seawing", beside the
/// Seawing Nova, is no typo of "Seawings".
bool _isWithinAName(String model, List<EquipmentCatalogueRecord> models) {
  final words = catalogueNameWords(model);
  return models.any(
    (record) => [
      record.model,
      ...record.aliases,
    ].any((name) => catalogueNameWords(name).toSet().containsAll(words)),
  );
}

/// The record whose model or alias [model] is the fewest edits from, or
/// null when it is a typo of none or as near to two (issue #5770).
EquipmentCatalogueRecord? _nearestSpelling(
  String model,
  List<EquipmentCatalogueRecord> records,
) {
  EquipmentCatalogueRecord? nearest;
  int? fewest;
  var tied = false;
  for (final record in records) {
    final edits = catalogueModelTypoEdits(model, [
      record.model,
      ...record.aliases,
    ]);
    if (edits == null || (fewest != null && edits > fewest)) continue;
    tied = edits == fewest;
    (nearest, fewest) = (record, edits);
  }
  return tied ? null : nearest;
}

/// The record whose model or alias shares the most words with [model]
/// under the extra-words rule, or null when none does or two tie.
EquipmentCatalogueRecord? _mostSharedWords(
  String model,
  List<EquipmentCatalogueRecord> records,
) {
  final mine = catalogueNameWords(model).toSet();
  EquipmentCatalogueRecord? best;
  var bestScore = 0;
  var tied = false;
  for (final record in records) {
    var score = 0;
    for (final name in [record.model, ...record.aliases]) {
      if (!catalogueExtraWordsMatch(model, name)) continue;
      final shared = catalogueNameWords(name).toSet().intersection(mine);
      if (shared.length > score) score = shared.length;
    }
    if (score == 0) continue;
    if (score > bestScore) {
      (best, bestScore, tied) = (record, score, false);
    } else if (score == bestScore) {
      tied = true;
    }
  }
  return tied ? null : best;
}
