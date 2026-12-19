import 'package:submersion/core/constants/dive_detail_sections.dart';

typedef _Id = DiveDetailSectionId;

/// Every Dive Details order a diver could have without arranging the cards:
/// each default that has shipped, as a saved list of its time reads back
/// today, then the current default (issue #5940).
///
/// The settings row is created holding the full default list and every save
/// writes it again, so before the order-customised flag existed nothing told
/// a diver who chose an order from one who never touched it. A saved order
/// that is one of these is the second kind. When a later release changes the
/// default, add the order it replaces here, before the current one.
///
/// The old defaults, rebuilt from the history of `defaultSections`:
/// 0. v1.4.0 to v1.4.6 (Mar to May 2026), before the Location card; its
///    missing `surfaceGps` reads in after `health`.
/// 1. May to Aug 2026.
/// 2. Aug to Sep 2026, Location paired with Tide.
/// 3. Sep 2026 to v1.8.8, Cylinders paired with Gas consumption.
const List<List<DiveDetailSectionId>> kShippedDiveDetailOrders = [
  [
    _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
    _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
    _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.weights, _Id.tanks,
    _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
    _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
    _Id.diveLab, _Id.dataSources,
  ],
  [
    _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
    _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
    _Id.tide, _Id.navTrack, _Id.surfaceGps, _Id.weights, _Id.tanks,
    _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
    _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
    _Id.diveLab, _Id.dataSources,
  ],
  [
    _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
    _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
    _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.tanks, _Id.weights,
    _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
    _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
    _Id.diveLab, _Id.dataSources,
  ],
  [
    _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
    _Id.tanks, _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude,
    _Id.health, _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.weights,
    _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
    _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
    _Id.diveLab, _Id.dataSources,
  ],
  DiveDetailSectionId.values,
];

/// Whether [sections] is in one of [orders]: its ids, kept to those the
/// order names, are that order.
///
/// Comparing only the ids an order names is what keeps a section added in a
/// later release, wherever `ensureAllSections` slots it in, from making an
/// untouched order look arranged. Visibility and fold state are not part of
/// the order.
bool isShippedDiveDetailOrder(
  List<DiveDetailSectionConfig> sections, {
  List<List<DiveDetailSectionId>> orders = kShippedDiveDetailOrders,
}) {
  for (final order in orders) {
    final named = order.toSet();
    final ids = [
      for (final s in sections)
        if (named.contains(s.id)) s.id,
    ];
    if (_sameOrder(ids, order)) return true;
  }
  return false;
}

bool _sameOrder(List<DiveDetailSectionId> a, List<DiveDetailSectionId> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The order the Dive Details page shows for a saved [sections] list whose
/// order-customised flag is [flag].
///
/// The order is the diver's own when [flag] is set, or when it is none of
/// [kShippedDiveDetailOrders] (a diver from before the flag, or a drag on a
/// build too old to set it); [sections] is then returned as it is. Otherwise
/// the page follows the current default, each card keeping the visibility
/// and fold state of its saved entry. `customised` is what the flag should
/// read from here on.
({List<DiveDetailSectionConfig> sections, bool customised})
resolveDiveDetailOrder(
  List<DiveDetailSectionConfig> sections, {
  required bool flag,
}) {
  if (flag || !isShippedDiveDetailOrder(sections)) {
    return (sections: sections, customised: true);
  }
  final saved = {for (final s in sections) s.id: s};
  return (
    sections: [
      for (final d in DiveDetailSectionConfig.defaultSections) saved[d.id] ?? d,
    ],
    customised: false,
  );
}
