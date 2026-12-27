import 'package:submersion/core/constants/equipment_detail_sections.dart';

/// From this content width the gear item page shows a side rail beside its
/// main column (issue #6209). Beside the gear list this is a window of
/// about 1440.
const double kEquipmentDetailRailMinContentWidth = 760;

/// The rail's share of the content width, and what it is held between.
const double _railFraction = 0.36;
const double _railMinWidth = 320;
const double _railMaxWidth = 380;

/// The column a gear item's card sits in on a wide page.
enum EquipmentDetailColumn {
  /// The wide column: the long cards.
  main,

  /// The side rail: the short status and reference cards.
  rail,
}

/// Where each card of the gear item page sits on a wide page.
///
/// Membership is by card kind and never by what a card loaded, so a card
/// that arrives late or hides itself moves nothing between columns. Both
/// switches are exhaustive: a new section does not compile until placed.
extension EquipmentDetailSectionColumn on EquipmentDetailSectionId {
  EquipmentDetailColumn get column => switch (this) {
    EquipmentDetailSectionId.serviceClocks ||
    EquipmentDetailSectionId.location ||
    EquipmentDetailSectionId.passport ||
    EquipmentDetailSectionId.manufacturer ||
    EquipmentDetailSectionId.firmware ||
    EquipmentDetailSectionId.transmitter ||
    EquipmentDetailSectionId.exposure ||
    EquipmentDetailSectionId.twinSet => EquipmentDetailColumn.rail,
    EquipmentDetailSectionId.diveComputer ||
    EquipmentDetailSectionId.details ||
    EquipmentDetailSectionId.fills ||
    EquipmentDetailSectionId.condition ||
    EquipmentDetailSectionId.childItems ||
    EquipmentDetailSectionId.photos ||
    EquipmentDetailSectionId.divePhotos ||
    EquipmentDetailSectionId.observations ||
    EquipmentDetailSectionId.components ||
    EquipmentDetailSectionId.unitConfigurations ||
    EquipmentDetailSectionId.linkedFiles ||
    EquipmentDetailSectionId.sharingHistory ||
    EquipmentDetailSectionId.serviceHistory ||
    EquipmentDetailSectionId.notes ||
    EquipmentDetailSectionId.documents => EquipmentDetailColumn.main,
  };

  /// Whether this card, shown, always draws something, and so is reason
  /// enough for its column to be there. The others can draw nothing: the
  /// manufacturer's pages, a twin set and a transmitter's card in the rail;
  /// in the main column the notes of an item with none, and the cards that
  /// wait on a read or hide when they have nothing to say. A column of only
  /// those could be blank.
  bool get alwaysDraws => switch (this) {
    EquipmentDetailSectionId.details ||
    EquipmentDetailSectionId.photos ||
    EquipmentDetailSectionId.divePhotos ||
    EquipmentDetailSectionId.observations ||
    EquipmentDetailSectionId.components ||
    EquipmentDetailSectionId.unitConfigurations ||
    EquipmentDetailSectionId.serviceHistory ||
    EquipmentDetailSectionId.serviceClocks ||
    EquipmentDetailSectionId.location ||
    EquipmentDetailSectionId.passport ||
    EquipmentDetailSectionId.firmware ||
    EquipmentDetailSectionId.exposure => true,
    EquipmentDetailSectionId.manufacturer ||
    EquipmentDetailSectionId.transmitter ||
    EquipmentDetailSectionId.twinSet ||
    EquipmentDetailSectionId.diveComputer ||
    EquipmentDetailSectionId.fills ||
    EquipmentDetailSectionId.condition ||
    EquipmentDetailSectionId.childItems ||
    EquipmentDetailSectionId.linkedFiles ||
    EquipmentDetailSectionId.sharingHistory ||
    EquipmentDetailSectionId.notes ||
    EquipmentDetailSectionId.documents => false,
  };

  /// Whether this card, shown, is reason enough for a rail: a rail card
  /// that always draws.
  bool get opensRail => column == EquipmentDetailColumn.rail && alwaysDraws;
}

/// The rail's width on a page whose content is [contentWidth] wide, or null
/// when the page is too narrow for a rail.
double? equipmentDetailRailWidth(double contentWidth) =>
    contentWidth < kEquipmentDetailRailMinContentWidth
    ? null
    : (contentWidth * _railFraction)
          .clamp(_railMinWidth, _railMaxWidth)
          .toDouble();

/// The [shown] sections split into the two columns of a wide page, each in
/// the order given. Each column needs a card that always draws
/// ([EquipmentDetailSectionColumn.alwaysDraws]): without one in the rail,
/// or without one beside it in the main column, there is no rail and every
/// section stays in the main column, in its place.
({List<EquipmentDetailSectionId> main, List<EquipmentDetailSectionId> rail})
splitEquipmentDetailSections(List<EquipmentDetailSectionId> shown) {
  bool holds(EquipmentDetailColumn column) =>
      shown.any((id) => id.column == column && id.alwaysDraws);
  if (!holds(EquipmentDetailColumn.main) ||
      !holds(EquipmentDetailColumn.rail)) {
    return (main: shown, rail: const []);
  }
  return (
    main: [
      for (final id in shown)
        if (id.column == EquipmentDetailColumn.main) id,
    ],
    rail: [
      for (final id in shown)
        if (id.column == EquipmentDetailColumn.rail) id,
    ],
  );
}
