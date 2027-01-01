import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/core/domain/catalogue_seen.dart';

/// An estimated gear value: the catalogue record it came from and the
/// figure, in canonical units (issue #5145).
typedef GearValueEstimateMark = ({String from, double value});

/// What a diver has settled about equipment catalogue records for one item,
/// stored as JSON in `equipment.catalogue_answers` (issue #5118). The shape
/// follows the site catalogue's `SiteCatalogueAnswers`.
///
/// The item's link (`catalogueId`) says which record it is. This holds the
/// rest: records the diver said are not this item, the fields of a record
/// the diver left empty when it was offered, and values the diver took as an
/// estimate from a similar model.
class EquipmentCatalogueAnswers extends Equatable {
  const EquipmentCatalogueAnswers({
    this.notSame = const {},
    this.declined = const {},
    this.estimates = const {},
    this.seen = const {},
    this.unknown = const {},
  });

  static const empty = EquipmentCatalogueAnswers();

  static const _notKey = 'not';
  static const _declinedKey = 'declined';
  static const _estimatesKey = 'est';
  static const _seenKey = 'seen';
  static const _fromKey = 'from';
  static const _valueKey = 'v';

  /// Record ids the diver said are not this item ("Not this model").
  final Set<String> notSame;

  /// For a record id, the names of the fields the diver left unticked when
  /// the item had them empty. They are not offered again from that record.
  /// The names are stored, so they are never renamed: `brand`, `model` or
  /// an attribute key.
  final Map<String, Set<String>> declined;

  /// For an attribute key, the estimate the diver took for it. A mark counts
  /// only while the item's value still equals it ([estimateFor]), so a value
  /// typed later, or written by a build that does not know estimates, reads
  /// as the diver's own.
  final Map<String, GearValueEstimateMark> estimates;

  /// For a record id, what the diver last saw of it (issue #5218): the
  /// catalogue's date and the record's value of each field, in the form the
  /// offer compares. A later catalogue that moves away from a remembered
  /// value offers the change as an update.
  final Map<String, CatalogueSeen> seen;

  /// Keys a newer build wrote that this one does not know. Kept as read, so
  /// rewriting the value here does not drop them.
  final Map<String, Object?> unknown;

  bool get isEmpty =>
      notSame.isEmpty &&
      declined.values.every((fields) => fields.isEmpty) &&
      estimates.isEmpty &&
      seen.isEmpty &&
      unknown.isEmpty;

  /// Reads the stored text. Never throws: text that is missing, is not
  /// JSON, or is JSON of another shape reads as no answers, and a part of
  /// the wrong shape is skipped.
  factory EquipmentCatalogueAnswers.decode(String? text) {
    if (text == null || text.trim().isEmpty) return empty;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return empty;
    }
    if (json is! Map) return empty;
    final declined = <String, Set<String>>{};
    if (json[_declinedKey] case final Map<dynamic, dynamic> raw) {
      for (final MapEntry(:key, :value) in raw.entries) {
        final fields = _strings(value);
        if (key is String && fields.isNotEmpty) declined[key] = fields;
      }
    }
    final estimates = <String, GearValueEstimateMark>{};
    if (json[_estimatesKey] case final Map<dynamic, dynamic> raw) {
      for (final MapEntry(:key, :value) in raw.entries) {
        if (key is String && value is Map) {
          final from = value[_fromKey];
          final figure = value[_valueKey];
          if (from is String && figure is num && figure.isFinite) {
            estimates[key] = (from: from, value: figure.toDouble());
          }
        }
      }
    }
    return EquipmentCatalogueAnswers(
      notSame: _strings(json[_notKey]),
      declined: declined,
      estimates: estimates,
      seen: decodeCatalogueSeen(json[_seenKey]),
      unknown: {
        for (final MapEntry(:key, :value) in json.entries)
          if (key is String &&
              key != _notKey &&
              key != _declinedKey &&
              key != _estimatesKey &&
              key != _seenKey)
            key: value,
      },
    );
  }

  static Set<String> _strings(Object? value) =>
      value is List ? value.whereType<String>().toSet() : const {};

  /// The text to store, or null when there is nothing to remember. Sorted,
  /// so equal answers are always written alike and a rewrite that changes
  /// nothing does not look like an edit.
  String? encode() {
    if (isEmpty) return null;
    final kept = {
      for (final MapEntry(:key, :value) in declined.entries)
        if (value.isNotEmpty) key: value.toList()..sort(),
    };
    return jsonEncode({
      if (kept.isNotEmpty)
        _declinedKey: {
          for (final key in kept.keys.toList()..sort()) key: kept[key],
        },
      if (estimates.isNotEmpty)
        _estimatesKey: {
          for (final key in estimates.keys.toList()..sort())
            key: {
              _fromKey: estimates[key]!.from,
              _valueKey: estimates[key]!.value,
            },
        },
      if (notSame.isNotEmpty) _notKey: notSame.toList()..sort(),
      if (seen.isNotEmpty) _seenKey: encodeCatalogueSeen(seen),
      for (final key in unknown.keys.toList()..sort()) key: unknown[key],
    });
  }

  EquipmentCatalogueAnswers copyWith({
    Set<String>? notSame,
    Map<String, Set<String>>? declined,
    Map<String, GearValueEstimateMark>? estimates,
    Map<String, CatalogueSeen>? seen,
    Map<String, Object?>? unknown,
  }) => EquipmentCatalogueAnswers(
    notSame: notSame ?? this.notSame,
    declined: declined ?? this.declined,
    estimates: estimates ?? this.estimates,
    seen: seen ?? this.seen,
    unknown: unknown ?? this.unknown,
  );

  /// With [recordId] remembered as not this item.
  EquipmentCatalogueAnswers withNotSame(String recordId) =>
      copyWith(notSame: {...notSame, recordId});

  /// With [fieldNames] left empty for [recordId], added to any before.
  EquipmentCatalogueAnswers withDeclined(
    String recordId,
    Iterable<String> fieldNames,
  ) {
    final fields = {...?declined[recordId], ...fieldNames};
    if (fields.isEmpty) return this;
    return copyWith(declined: {...declined, recordId: fields});
  }

  /// With [value] for [key] taken as an estimate from the record [from].
  EquipmentCatalogueAnswers withEstimate(
    String key,
    String from,
    double value,
  ) => copyWith(estimates: {...estimates, key: (from: from, value: value)});

  /// Without an estimate for [key].
  EquipmentCatalogueAnswers withoutEstimate(String key) {
    if (!estimates.containsKey(key)) return this;
    return copyWith(estimates: {...estimates}..remove(key));
  }

  /// With [values] remembered as seen of [recordId] in a catalogue dated
  /// [asOf], merged into any remembered before field by field.
  EquipmentCatalogueAnswers withSeen(
    String recordId,
    DateTime asOf,
    Map<String, Object> values,
  ) => copyWith(seen: catalogueSeenWith(seen, recordId, asOf, values));

  /// Without anything remembered of [recordId].
  EquipmentCatalogueAnswers withoutSeen(String recordId) {
    if (!seen.containsKey(recordId)) return this;
    return copyWith(seen: {...seen}..remove(recordId));
  }

  /// With what is remembered of any record but [recordId] forgotten (all of
  /// it when [recordId] is null): only the record an item is linked to has
  /// a remembered view, so an unlink or a relink drops the old one.
  EquipmentCatalogueAnswers withSeenOnlyFor(String? recordId) {
    if (seen.keys.every((id) => id == recordId)) return this;
    return copyWith(
      seen: {
        for (final MapEntry(:key, :value) in seen.entries)
          if (key == recordId) key: value,
      },
    );
  }

  /// The estimate for [key] while the item's value [current] still equals
  /// it; null once the value differs or is gone.
  GearValueEstimateMark? estimateFor(String key, double? current) {
    final mark = estimates[key];
    if (mark == null || current == null) return null;
    return (current - mark.value).abs() < 1e-9 ? mark : null;
  }

  @override
  List<Object?> get props => [notSame, declined, estimates, seen, unknown];
}
