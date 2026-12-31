import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_browse.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';

/// How many similar models a model page lists.
const int kSimilarCatalogueRecordLimit = 5;

/// How far apart two values of [key] are, from 0 (the same) towards 1.
/// Figures (numbers, and thicknesses and focal lengths by their leading
/// figure) by their relative difference; anything else is the same or not.
double _distance(String key, Object a, Object b) {
  final def = EquipmentAttributeCatalog.defFor(key);
  final x = def == null ? null : catalogueMeasure(def, a);
  final y = def == null ? null : catalogueMeasure(def, b);
  if (x != null && y != null) {
    final larger = x.abs() > y.abs() ? x.abs() : y.abs();
    return larger == 0 ? 0 : (x - y).abs() / larger;
  }
  return catalogueNameKey(a.toString()) == catalogueNameKey(b.toString())
      ? 0
      : 1;
}

/// The records of [record]'s type whose specs are closest to its own, up
/// to [limit]: the mean distance over every key [record] gives, a key the
/// other lacks counting as fully apart, so one exact match never outranks
/// several close ones. A record that shares no key with [record] is never
/// listed. Equal distances put [record]'s maker first, then go by name.
/// Specs decide, not makers: the value estimate's "similar model" (issue
/// #5145) answers another question.
List<EquipmentCatalogueRecord> similarCatalogueRecords(
  EquipmentCatalogue catalogue,
  EquipmentCatalogueRecord record, {
  int limit = kSimilarCatalogueRecordLimit,
}) {
  final maker = catalogueNameKey(record.manufacturer);
  final scored = <({EquipmentCatalogueRecord record, double distance})>[];
  for (final other in catalogue.recordsOfType(record.type)) {
    if (other.id == record.id) continue;
    var total = 0.0;
    var shared = 0;
    for (final MapEntry(:key, :value) in record.attributes.entries) {
      final theirs = other.attributes[key];
      if (theirs == null) continue;
      total += _distance(key, value, theirs);
      shared++;
    }
    if (shared == 0) continue;
    final missing = record.attributes.length - shared;
    scored.add((
      record: other,
      distance: (total + missing) / record.attributes.length,
    ));
  }
  scored.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    if (byDistance != 0) return byDistance;
    final aSame = catalogueNameKey(a.record.manufacturer) == maker;
    final bSame = catalogueNameKey(b.record.manufacturer) == maker;
    if (aSame != bSame) return aSame ? -1 : 1;
    return compareTextForSort(
      '${a.record.manufacturer} ${a.record.model}',
      '${b.record.manufacturer} ${b.record.model}',
    );
  });
  return [for (final s in scored.take(limit)) s.record];
}
