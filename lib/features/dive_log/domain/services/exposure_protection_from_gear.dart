import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The exposure protection a suit in a dive's gear stands for, or null for
/// an item that is no suit (issue #5144). A wetsuit's curated `suit_style`
/// says which: a shorty and a semi-dry are their own kinds; a full or
/// two-piece suit, or one with no style, is a plain wetsuit. The style is
/// trimmed, as the Insights suit query reads it, so a padded value from a
/// sync or an import lands on the same kind.
ExposureProtection? exposureProtectionOfSuit(EquipmentItem item) =>
    switch (item.type) {
      EquipmentType.drysuit => ExposureProtection.drysuit,
      EquipmentType.wetsuit => switch (item
          .attrText(EquipmentAttrKeys.suitStyle)
          ?.trim()) {
        'shorty' => ExposureProtection.shorty,
        'semi_dry' => ExposureProtection.semiDry,
        _ => ExposureProtection.wetsuit,
      },
      _ => null,
    };

/// A dive's exposure protection as its gear decides it (issue #5144).
///
/// While a suit is in the dive's gear, that suit says what was worn and the
/// dive's own [Dive.exposureProtection] is only kept for when the suit is
/// removed. With several suits, the warmest wins: [ExposureProtection] is
/// declared in warmth order, so the highest index is the warmest.
/// `diveEffectiveExposureProtectionSql` is the SQL twin.
extension DiveExposureProtectionFromGear on Dive {
  /// The suit in this dive's gear that decides its protection, or null when
  /// the gear holds no suit. Of two equally warm suits, the thicker (one
  /// with no curated thickness counts as thinnest), then the first listed:
  /// the order the Insights suit chart picks a dive's suit by.
  EquipmentItem? get exposureSuit {
    EquipmentItem? best;
    var bestRank = -1;
    var bestMm = double.negativeInfinity;
    for (final item in equipment) {
      final rank = exposureProtectionOfSuit(item)?.index;
      if (rank == null) continue;
      final mm =
          item.attrNum(EquipmentAttrKeys.thicknessMm) ??
          double.negativeInfinity;
      if (rank > bestRank || (rank == bestRank && mm > bestMm)) {
        best = item;
        bestRank = rank;
        bestMm = mm;
      }
    }
    return best;
  }

  /// What [exposureSuit] stands for, or null when the gear holds no suit.
  ExposureProtection? get gearExposureProtection {
    final suit = exposureSuit;
    return suit == null ? null : exposureProtectionOfSuit(suit);
  }

  /// The protection the dive shows: its gear's suit, else its own pick.
  ExposureProtection? get effectiveExposureProtection =>
      gearExposureProtection ?? exposureProtection;
}
