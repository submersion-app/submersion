import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The label of the date an item left the diver's hands, by the status
/// that ended ownership (issue #5588): Retired on, Sold on, Lost on. Null
/// for a status that does not end it.
String? ownershipEndLabel(AppLocalizations l10n, EquipmentStatus status) =>
    switch (status) {
      EquipmentStatus.retired => l10n.equipment_ownershipEnd_retiredOnLabel,
      EquipmentStatus.sold => l10n.equipment_ownershipEnd_soldOnLabel,
      EquipmentStatus.lost => l10n.equipment_ownershipEnd_lostOnLabel,
      _ => null,
    };
