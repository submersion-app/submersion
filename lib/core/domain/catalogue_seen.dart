import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

/// What a diver last saw of one catalogue record (issue #5218): the date of
/// the catalogue the values came from and, per field, the record's value in
/// the canonical form the offer compares.
///
/// Values are JSON-safe: a [String], a [num], or a [List] of strings or
/// numbers (a number may be null in a list, as for a depth with only a
/// maximum). Shared by the gear and the site catalogue answers.
class CatalogueSeen extends Equatable {
  const CatalogueSeen({required this.asOf, required this.values});

  /// The `generated_at` of the catalogue the values were read from. A
  /// device whose catalogue is older neither offers an update for the
  /// record nor rewrites this.
  final DateTime asOf;

  /// Field name to the record's value as the diver last saw it.
  final Map<String, Object> values;

  /// With [more] merged in field by field, and the later of the two dates.
  CatalogueSeen merged(DateTime asOf, Map<String, Object> more) =>
      CatalogueSeen(
        asOf: asOf.isAfter(this.asOf) ? asOf.toUtc() : this.asOf,
        values: {...values, ...more},
      );

  @override
  List<Object?> get props => [asOf, values];
}

const _atKey = 'at';
const _valuesKey = 'v';

/// Whether two remembered or compared values are the same: numbers by
/// value (an int read back from JSON equals the double written), lists
/// element by element.
bool catalogueSeenEquals(Object? a, Object? b) =>
    const DeepCollectionEquality().equals(_canonical(a), _canonical(b));

Object? _canonical(Object? value) => switch (value) {
  final num n => n.toDouble(),
  final List<Object?> list => [for (final e in list) _canonical(e)],
  _ => value,
};

/// A value as `seen` stores it, or null when it is not one it can hold.
Object? _readValue(Object? raw) => switch (raw) {
  final String text => text,
  final num n when n.isFinite => n,
  final List<Object?> list
      when list.every(
        (e) => e == null || e is String || (e is num && e.isFinite),
      ) =>
    List<Object?>.unmodifiable(list),
  _ => null,
};

/// Reads the stored `seen` map. Never throws: an entry without a readable
/// date or values is skipped, and a value of a shape it cannot hold is
/// left out of its entry.
Map<String, CatalogueSeen> decodeCatalogueSeen(Object? raw) {
  if (raw is! Map) return const {};
  final seen = <String, CatalogueSeen>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    if (key is! String || value is! Map) continue;
    final at = value[_atKey];
    final asOf = at is String ? DateTime.tryParse(at)?.toUtc() : null;
    final rawValues = value[_valuesKey];
    if (asOf == null || rawValues is! Map) continue;
    seen[key] = CatalogueSeen(
      asOf: asOf,
      values: {
        for (final MapEntry(key: field, value: v) in rawValues.entries)
          if (field is String) field: ?_readValue(v),
      },
    );
  }
  return seen;
}

/// The stored form of [seen], sorted so equal answers encode alike.
Map<String, Object> encodeCatalogueSeen(Map<String, CatalogueSeen> seen) => {
  for (final id in seen.keys.toList()..sort())
    id: {
      _atKey: seen[id]!.asOf.toUtc().toIso8601String(),
      _valuesKey: {
        for (final field in seen[id]!.values.keys.toList()..sort())
          field: seen[id]!.values[field]!,
      },
    },
};

/// [seen] with [values] merged in for [recordId] (see [CatalogueSeen.merged]).
Map<String, CatalogueSeen> catalogueSeenWith(
  Map<String, CatalogueSeen> seen,
  String recordId,
  DateTime asOf,
  Map<String, Object> values,
) => {
  ...seen,
  recordId:
      seen[recordId]?.merged(asOf, values) ??
      CatalogueSeen(asOf: asOf.toUtc(), values: {...values}),
};

/// Whether a catalogue dated [catalogueDate] may offer or rewrite what is
/// remembered for a record ([entry]): not when it has no date, nor when it
/// is older than the one the diver last saw.
bool catalogueMayUse(DateTime? catalogueDate, CatalogueSeen? entry) =>
    catalogueDate != null &&
    (entry == null || !catalogueDate.isBefore(entry.asOf));

/// A review row's corrections as one key (issue #5218): each field and its
/// new value, sorted by field and encoded as JSON, so no value can read as
/// another field's entry and equal corrections always give the same key.
String catalogueUpdatesKey(Map<String, Object?> newValues) => jsonEncode({
  for (final field in newValues.keys.toList()..sort()) field: newValues[field],
});
