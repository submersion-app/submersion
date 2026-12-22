import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_gap_field.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Why a site and a catalogue record are taken for the same place.
enum CataloguePairKind {
  /// The site is already linked to the record.
  linked,

  /// The same name, within the pairing distance.
  sure,

  /// Within the pairing distance under another name.
  nearby,

  /// The same name, and the site has no position to compare.
  named,
}

/// One of the diver's sites with the catalogue record believed to be the
/// same place, and what the record would add to the site.
class CataloguePair extends Equatable {
  const CataloguePair({
    required this.site,
    required this.record,
    required this.kind,
    required this.fields,
    this.distanceMeters,
    this.updates = const {},
  });

  final DiveSite site;
  final CatalogueSite record;
  final CataloguePairKind kind;

  /// The record's details the site has empty, in the order they are shown.
  final Set<CatalogueGapField> fields;

  /// How far apart the two are; null when either has no position.
  final double? distanceMeters;

  /// For a linked site, the record's changes to values the site holds
  /// since the diver last saw them (issue #5218), in the order shown.
  final Map<CatalogueGapField, SiteFieldUpdate> updates;

  bool get hasUpdates => updates.isNotEmpty;

  /// Whether applying the pair links the site: true unless it is linked
  /// already.
  bool get addsLink => site.catalogueId == null;

  /// Whether the pair is listed ticked. Only a pair the app is sure of,
  /// and never one that would give the site a position or whose record
  /// has not been checked against a traceable source: those the diver
  /// ticks themselves. A linked pair with nothing to fill and only updates
  /// that start unticked has nothing a tick would apply; a pair that links
  /// always has the link.
  bool get preTicked =>
      (kind == CataloguePairKind.linked || kind == CataloguePairKind.sure) &&
      !fields.contains(CatalogueGapField.position) &&
      record.trust == CatalogueTrust.verified &&
      (addsLink ||
          fields.isNotEmpty ||
          updates.values.any((u) => u.startTicked));

  /// The updates ticked to start, on the list and in the comparison: those
  /// that start ticked, from a record checked against a traceable source.
  /// A researched record's updates the diver ticks themselves. An update
  /// that starts unticked stays offered until answered in the comparison
  /// (issue #5218).
  Map<CatalogueGapField, SiteFieldUpdate> get tickedUpdates => {
    if (record.trust == CatalogueTrust.verified)
      for (final MapEntry(:key, :value) in updates.entries)
        if (value.startTicked) key: value,
  };

  /// The site, the record, the fields on offer and each update with its
  /// new value. The notice on the Sites page remembers these, so a pair
  /// whose offer has grown, or whose record changed a value again, counts
  /// as new.
  String get key {
    final names = [for (final field in fields) field.name]..sort();
    final base = '${site.id}|${record.id}|${names.join(',')}';
    if (updates.isEmpty) return base;
    final changed = [
      for (final MapEntry(:key, :value) in updates.entries)
        '${key.name}=${value.now}',
    ]..sort();
    return '$base|${changed.join(',')}';
  }

  @override
  List<Object?> get props => [
    site,
    record,
    kind,
    fields,
    distanceMeters,
    // An update holds lists, which a record compares by identity: listed
    // field by field so equal updates compare equal.
    [
      for (final MapEntry(key: field, value: u) in updates.entries)
        [field, u.was, u.now, u.yours, u.startTicked],
    ],
  ];
}
