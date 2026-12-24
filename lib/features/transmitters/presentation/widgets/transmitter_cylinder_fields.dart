import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/transmitters/presentation/widgets/transmitter_field_note.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which cylinder a transmitter reports for, in its key editor: a cylinder
/// from the diver's gear, or none because the diver moves the transmitter
/// between rented cylinders (issue #5838). The two exclude each other, so
/// the gear row goes while the switch is on.
class TransmitterCylinderFields extends StatelessWidget {
  const TransmitterCylinderFields({
    super.key,
    required this.onRentalCylinders,
    required this.offerRentalSwitch,
    required this.cylinderName,
    required this.onRentalChanged,
    required this.onPickGear,
    required this.onClearGear,
  });

  final bool onRentalCylinders;

  /// False for a transmitter on a configuration's cylinder, whose setup is
  /// not used: the switch would do nothing there.
  final bool offerRentalSwitch;

  /// The linked cylinder's name, or null for none.
  final String? cylinderName;
  final ValueChanged<bool> onRentalChanged;
  final VoidCallback onPickGear;
  final VoidCallback onClearGear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (offerRentalSwitch)
          SwitchListTile(
            key: const Key('transmitter_rental'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.transmitters_field_onRentalCylinders),
            subtitle: Text(l10n.transmitters_field_onRentalCylinders_subtitle),
            value: onRentalCylinders,
            onChanged: onRentalChanged,
          ),
        // Where the switch is not offered it cannot hide the row: a
        // transmitter on a configuration keeps it, whatever was stored.
        if (!onRentalCylinders || !offerRentalSwitch) ...[
          TransmitterFieldNote(l10n.transmitters_field_gear_subtitle),
          ListTile(
            key: const Key('transmitter_gear'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.transmitters_field_gear),
            subtitle: Text(cylinderName ?? l10n.transmitters_gear_none),
            trailing: cylinderName == null
                ? const Icon(Icons.chevron_right)
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: onClearGear,
                  ),
            onTap: onPickGear,
          ),
        ],
      ],
    );
  }
}

/// The cylinder's material in a transmitter's key editor, or none.
class TransmitterMaterialField extends StatelessWidget {
  const TransmitterMaterialField({
    super.key,
    required this.material,
    required this.onChanged,
  });

  final TankMaterial? material;
  final ValueChanged<TankMaterial?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DropdownButtonFormField<TankMaterial?>(
      key: const Key('transmitter_material'),
      initialValue: material,
      decoration: InputDecoration(labelText: l10n.transmitters_field_material),
      items: [
        DropdownMenuItem<TankMaterial?>(
          value: null,
          child: Text(l10n.transmitters_gear_none),
        ),
        for (final m in TankMaterial.values)
          DropdownMenuItem<TankMaterial?>(
            value: m,
            child: Text(m.localizedName(l10n)),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
