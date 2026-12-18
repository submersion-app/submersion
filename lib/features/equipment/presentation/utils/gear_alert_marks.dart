import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [marks] as a service alert's second line, worded as the equipment list
/// words them (issue #5622): the Identifier as the diver wrote it, the
/// serial as "S/N 4711", the purchase day in the diver's date format.
String gearMarksText(
  AppLocalizations l10n,
  UnitFormatter units,
  List<GearMark> marks,
) => [
  for (final mark in marks)
    switch (mark) {
      GearIdentifierMark(:final value) => value,
      GearSerialMark(:final value) => l10n.equipment_rowLabel_serial(value),
      GearSizeMark(:final value) => value,
      GearPurchasedMark(:final date) => l10n.equipment_rowLabel_purchased(
        units.formatDate(date),
      ),
    },
].join(gearNameSeparator);

/// [name] on one line, for a chip or a screen reader: the name, then its
/// marks.
String gearAlertNameText(
  AppLocalizations l10n,
  UnitFormatter units,
  GearAlertName name,
) => name.marks.isEmpty
    ? name.name
    : '${name.name}$gearNameSeparator${gearMarksText(l10n, units, name.marks)}';
