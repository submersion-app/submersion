import 'package:collection/collection.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

/// What part of an item a catalogue offer row would set.
enum CatalogueOfferFieldKind { brand, model, attribute }

/// One field a catalogue record would give an item (issue #5118).
class CatalogueOfferRow {
  const CatalogueOfferRow({
    required this.kind,
    required this.fieldName,
    required this.itemValue,
    required this.recordValue,
    required this.startTicked,
    this.previousValue,
  });

  final CatalogueOfferFieldKind kind;

  /// `brand`, `model` or the attribute key. Stored in the item's answers
  /// when the diver leaves an empty field unticked, so never renamed.
  final String fieldName;

  /// The item's value now: a [String] for brand, model, text and choice
  /// attributes, a [double] for numbers and flags (1 or 0); null when empty.
  final Object? itemValue;

  /// The record's value, in the same shape as [itemValue].
  final Object recordValue;

  /// Ticked when the item has the field empty; a value the diver holds is
  /// shown beside the record's but never replaced without a tick. An update
  /// starts ticked when the diver's value is the one the catalogue said
  /// before (issue #5218).
  final bool startTicked;

  /// For an update (issue #5218): what the record said when the diver last
  /// saw it, in the same shape as [recordValue]. Null for any other row.
  final Object? previousValue;

  /// Whether the row is a catalogue update to a value the diver holds.
  bool get isUpdate => previousValue != null;

  /// Whether applying the row corrects the diver's own spelling of a brand
  /// or model (issue #5770).
  bool get isCorrection =>
      startTicked &&
      !isUpdate &&
      kind != CatalogueOfferFieldKind.attribute &&
      itemValue != null;

  /// Whether leaving this row unticked is an answer to remember: the record
  /// would fill a field the diver has empty or only estimated. A brand or
  /// model of their own that they keep is not one, so the record's is
  /// offered again if they ever clear it (issue #5770).
  bool get isDeclinable => startTicked && !isUpdate && !isCorrection;

  /// The attribute key, for an attribute row.
  String? get attributeKey =>
      kind == CatalogueOfferFieldKind.attribute ? fieldName : null;

  /// This row starting ticked or not.
  CatalogueOfferRow withStartTicked(bool ticked) => CatalogueOfferRow(
    kind: kind,
    fieldName: fieldName,
    itemValue: itemValue,
    recordValue: recordValue,
    startTicked: ticked,
    previousValue: previousValue,
  );
}

/// What linking an item to [record] would add: the link, and a row per
/// field where the two differ.
class CatalogueOffer {
  const CatalogueOffer({
    required this.record,
    required this.addsLink,
    required this.rows,
    this.catalogueDate,
    this.leftOut = const {},
  });

  final EquipmentCatalogueRecord record;

  /// The date of the catalogue copy [record] was read from; null when
  /// unknown. Writing what the diver saw of the record needs it (issue
  /// #5218).
  final DateTime? catalogueDate;
  final bool addsLink;
  final List<CatalogueOfferRow> rows;

  /// The attributes the offer says nothing about, so the diver has not seen
  /// what the record states for them ([gearAnswersSeeing]).
  final Set<String> leftOut;

  int get tickedByDefault => rows.where((r) => r.startTicked).length;

  /// The rows that are catalogue updates to values the diver holds.
  List<CatalogueOfferRow> get updates => [
    for (final row in rows)
      if (row.isUpdate) row,
  ];

  bool get hasUpdates => rows.any((r) => r.isUpdate);
}

/// What the diver sees of [record], as `seen` remembers it (issue #5218):
/// brand, model and each curated attribute, in the form the offer compares.
Map<String, Object> catalogueSeenValues(EquipmentCatalogueRecord record) => {
  'brand': ?catalogueComparableText(record.manufacturer),
  'model': ?catalogueComparableText(record.model),
  for (final key in record.attributes.keys)
    key: ?catalogueComparableValue(record.attributeFor(key)),
};

String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The comparable value of an item's curated attribute, or null when the
/// item has none with content.
Object? _attributeValue(EquipmentItem item, String key) =>
    catalogueComparableValue(
      item.attributes.firstWhereOrNull((a) => !a.isCustom && a.key == key),
    );

/// An attribute's value as an offer row holds it ([CatalogueOfferRow.itemValue]),
/// or null when it has no content.
Object? catalogueComparableValue(EquipmentAttribute? attr) =>
    attr == null || !attr.hasContent ? null : _valueOf(attr);

/// A brand or model as an offer row holds it: trimmed, or null when blank.
String? catalogueComparableText(String? value) => _blankToNull(value);

Object? _valueOf(EquipmentAttribute attr) =>
    _blankToNull(attr.valueText) ?? attr.valueNum;

/// The rows [record] offers [working], the item as the editor holds it now.
///
/// Brand and model are offered only as a spelling the diver may take
/// (unticked): the names already resolved to the record. For each of the
/// record's attributes, an empty or estimated field is offered ticked, a
/// different value unticked, and an equal value not at all. An empty or
/// estimated field the diver turned down for this record before is not
/// offered again.
///
/// For an item linked to [record], a value the diver holds that the
/// catalogue has changed since the diver last saw it is an update (issue
/// #5218): the row carries the old value, and starts ticked when the
/// diver's value is that old one. Only a catalogue dated [catalogueDate],
/// no older than the one the diver last saw, offers an update.
///
/// With [namesTicked], the diver chose [record] by name (picked in the
/// catalogue browser, issue #5301): its brand and model rows are offered
/// even when declined before, and start ticked even over a name the diver
/// holds, which the review still lets them keep. A name in [misspelled]
/// (`brand`, `model`), found to be a typo of the record's, starts ticked
/// too (issue #5770).
///
/// The attributes in [leaveOut] are not offered
/// ([CatalogueOffer.leftOut]).
CatalogueOffer offerFor(
  EquipmentItem working,
  EquipmentCatalogueRecord record, {
  DateTime? catalogueDate,
  bool namesTicked = false,
  Set<String> misspelled = const {},
  Set<String> leaveOut = const {},
}) {
  final declined =
      working.catalogueAnswers.declined[record.id] ?? const <String>{};
  final seen = working.catalogueAnswers.seen[record.id];
  final remembered =
      working.catalogueId == record.id &&
          seen != null &&
          catalogueMayUse(catalogueDate, seen)
      ? seen.values
      : const <String, Object>{};
  // The old value of a field the catalogue has changed since the diver saw
  // it, when the diver holds a value of their own there.
  Object? was(String name, Object? mine, Object theirs) {
    final old = remembered[name];
    if (old == null || mine == null) return null;
    return catalogueSeenEquals(old, theirs) ? null : old;
  }

  // An empty value, or an estimate borrowed from a similar model (issue
  // #5145): the record's own figure fills it, so it starts ticked, and a
  // diver who turned it down is not asked again.
  bool fillable(Object? mine, String key) =>
      mine == null || isGearValueEstimated(working, key);
  final rows = <CatalogueOfferRow>[
    for (final (kind, name, mine, theirs) in [
      (
        CatalogueOfferFieldKind.brand,
        'brand',
        _blankToNull(working.brand),
        record.manufacturer,
      ),
      (
        CatalogueOfferFieldKind.model,
        'model',
        _blankToNull(working.model),
        record.model,
      ),
    ])
      if (mine != theirs &&
          (namesTicked || !(mine == null && declined.contains(name))))
        _row(
          kind,
          name,
          mine,
          theirs,
          namesTicked || mine == null || misspelled.contains(name),
          namesTicked ? null : was(name, mine, theirs),
        ),
    for (final key in record.attributes.keys.whereNot(leaveOut.contains))
      if (record.attributeFor(key) case final attr?)
        if ((_attributeValue(working, key), _valueOf(attr))
            case (final mine, final theirs?)
            when mine != theirs &&
                !(fillable(mine, key) && declined.contains(key)))
          _row(
            CatalogueOfferFieldKind.attribute,
            key,
            mine,
            theirs,
            fillable(mine, key),
            fillable(mine, key) ? null : was(key, mine, theirs),
          ),
  ];
  return CatalogueOffer(
    record: record,
    addsLink: working.catalogueId != record.id,
    rows: _withDependentStartTicks(
      rows,
      (key) => _attributeValue(working, key),
    ),
    catalogueDate: catalogueDate,
    leftOut: leaveOut,
  );
}

/// The first stage a review of [record] reads and writes, for an item
/// assembled from [firstStages]: the only one, and only for a regulator's
/// record (issue #5807).
EquipmentItem? firstStageFor(
  EquipmentCatalogueRecord record,
  List<EquipmentItem> firstStages,
) => record.type == EquipmentType.regulator && firstStages.length == 1
    ? firstStages.single
    : null;

/// [offerFor] for an item assembled from [firstStages] (issue #5807).
///
/// With one, its connection, ports and ratings are what the record is
/// compared with, in place of any the set stores itself. With several they
/// are not offered: the record does not say which first stage it describes.
/// Without one, and for a record that is no regulator, it is the item's own
/// offer.
CatalogueOffer offerForGear(
  EquipmentItem working,
  EquipmentCatalogueRecord record, {
  List<EquipmentItem> firstStages = const [],
  DateTime? catalogueDate,
  bool namesTicked = false,
  Set<String> misspelled = const {},
}) {
  final stage = firstStageFor(record, firstStages);
  return offerFor(
    stage == null ? working : withFirstStageSpecsOf(working, stage),
    record,
    catalogueDate: catalogueDate,
    namesTicked: namesTicked,
    misspelled: misspelled,
    leaveOut: {
      if (record.type == EquipmentType.regulator && firstStages.length > 1)
        ...kFirstStageSpecKeys,
    },
  );
}

/// [rows] kept consistent with what a dependent row, such as a DIN thread
/// (issue #5808), depends on; the save would drop it otherwise.
///
/// A dependent row no tick can satisfy is left out: neither the item's own
/// value, from [itemValueOf], nor an offered row of the record's meets it.
/// One that only a row left unticked would satisfy starts unticked.
List<CatalogueOfferRow> _withDependentStartTicks(
  List<CatalogueOfferRow> rows,
  Object? Function(String key) itemValueOf,
) {
  CatalogueOfferRow? parentRow(String key) =>
      rows.where((r) => r.fieldName == key).firstOrNull;
  AttributeDependency? dependencyOf(CatalogueOfferRow row) =>
      switch (row.attributeKey) {
        final key? => EquipmentAttributeCatalog.defFor(key)?.shownWhen,
        null => null,
      };
  bool canBeMet(AttributeDependency dependency) =>
      switch (parentRow(dependency.key)) {
        final parent? =>
          parent.recordValue == dependency.value ||
              parent.itemValue == dependency.value,
        null => itemValueOf(dependency.key) == dependency.value,
      };
  Object? valueAfterStart(String key) => switch (parentRow(key)) {
    final parent? => parent.startTicked ? parent.recordValue : parent.itemValue,
    null => itemValueOf(key),
  };

  return [
    for (final row in rows)
      if (dependencyOf(row) case final dependency?) ...[
        if (canBeMet(dependency))
          row.startTicked && valueAfterStart(dependency.key) != dependency.value
              ? row.withStartTicked(false)
              : row,
      ] else
        row,
  ];
}

/// A row; with [previous], an update that starts ticked when the diver's
/// value is the old one.
CatalogueOfferRow _row(
  CatalogueOfferFieldKind kind,
  String name,
  Object? mine,
  Object theirs,
  bool fillable,
  Object? previous,
) => CatalogueOfferRow(
  kind: kind,
  fieldName: name,
  itemValue: mine,
  recordValue: theirs,
  startTicked: previous == null
      ? fillable
      : catalogueSeenEquals(mine, previous),
  previousValue: previous,
);

/// [answers] with what the diver saw of [offer]'s record (issue #5218),
/// once they answered its review: every field the record states, in the
/// form the offer compares, dated by the catalogue the offer was read from.
///
/// The fields in [unsettled], and those the offer left out
/// ([CatalogueOffer.leftOut]), keep what was remembered of them, so an
/// update the diver has not answered stays offered. Linking starts afresh, and
/// what was remembered of any other record is dropped. Nothing is written
/// when the offer's catalogue is undated or older than the one the diver
/// last saw the record in.
EquipmentCatalogueAnswers gearAnswersSeeing(
  EquipmentCatalogueAnswers answers,
  CatalogueOffer offer, {
  Set<String> unsettled = const {},
}) {
  final record = offer.record;
  final base = answers.withSeenOnlyFor(offer.addsLink ? null : record.id);
  final date = offer.catalogueDate;
  if (date == null || !catalogueMayUse(date, base.seen[record.id])) {
    return base;
  }
  final unanswered = {...unsettled, ...offer.leftOut};
  return base.withSeen(record.id, date, {
    for (final MapEntry(:key, :value) in catalogueSeenValues(record).entries)
      if (offer.addsLink || !unanswered.contains(key)) key: value,
  });
}

/// Whether the gear editor shows the catalogue line for [offer].
///
/// Never for a record the diver said is not this item, nor for an item
/// linked to another record. An unlinked item always sees it, so the link
/// can be made even when every value already agrees. A linked item sees it
/// only while the record has an empty field to fill or an update to a value
/// the diver holds (issue #5218).
bool showOfferLine(EquipmentItem working, CatalogueOffer offer) {
  if (working.catalogueAnswers.notSame.contains(offer.record.id)) return false;
  final linked = working.catalogueId;
  if (linked == null) return true;
  if (linked != offer.record.id) return false;
  return offer.tickedByDefault > 0 || offer.hasUpdates;
}

/// The link [working] keeps at Save: dropped when its record is in
/// [catalogue] and the item's brand and model no longer name it
/// ([catalogueNamesRecord]: exactly, with extra words or through a typo, so
/// a link made from a near miss stays, issues #5196 and #5770). A record this copy of the
/// catalogue lacks keeps its link: another device may know it.
String? catalogueIdAfterRename(
  EquipmentItem working,
  EquipmentCatalogue catalogue,
) {
  final linked = working.catalogueId;
  if (linked == null) return null;
  final record = catalogue.byId(linked);
  if (record == null) return linked;
  return catalogueNamesRecord(working, record, catalogue) ? linked : null;
}
