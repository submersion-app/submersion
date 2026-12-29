import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_labels_of.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_dropdown_label.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Transmitter gear item on a saved cylinder (issue #5323). A download
/// that reports exactly a configuration's transmitters, in a mode that fits
/// it, sets those tanks up from its cylinders, so one transmitter can sit on
/// a twin set in one configuration and a sidemount cylinder in another.
///
/// Each transmitter once per configuration: [taken] are those the
/// configuration's other cylinders name, and are not offered. Retired and
/// sold transmitters are not offered either, except the one this cylinder
/// already names.
class CylinderConfigTransmitterField extends ConsumerWidget {
  const CylinderConfigTransmitterField({
    super.key,
    required this.transmitterEquipmentId,
    required this.taken,
    required this.onChanged,
  });

  static const fieldKey = ValueKey('cylinderConfigItem.transmitter');

  final String? transmitterEquipmentId;
  final Set<String> taken;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selected = transmitterEquipmentId;
    bool isTransmitter(EquipmentItem e) => e.type == EquipmentType.transmitter;
    // `value`, not `valueOrNull`: it keeps the previous list while the
    // provider reloads, so the field does not flicker to None.
    final active = [
      ...?ref.watch(activeEquipmentProvider).value?.where(isTransmitter),
    ];
    final leftKit = [
      for (final e
          in ref.watch(leftKitEquipmentProvider).value ??
              const <EquipmentItem>[])
        if (isTransmitter(e) && e.id == selected) e,
    ];
    // One the diver does not keep with their gear (#3326) is offered only
    // where it is already named, so the field never reads None over a link
    // that is still stored.
    final outsideKit = [
      if (selected != null)
        for (final e
            in ref.watch(allEquipmentProvider).value ?? const <EquipmentItem>[])
          if (e.id == selected && isTransmitter(e) && e.isOutsideKit) e,
    ];
    final options = [
      for (final e in [...active, ...leftKit, ...outsideKit])
        if (e.id == selected || !taken.contains(e.id)) e,
    ];
    final labels = equipmentRowLabelsOf(context, ref, options);
    final known = options.any((e) => e.id == selected);
    return KeyedSubtree(
      // The field holds its value internally; a value set from outside (a
      // reload that brings the selected item) starts a fresh field.
      key: ValueKey((selected, known)),
      child: DropdownButtonFormField<String?>(
        key: fieldKey,
        initialValue: known ? selected : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: l10n.cylinderConfigs_transmitter,
          helperText: l10n.cylinderConfigs_transmitterHelp,
          helperMaxLines: 3,
          isDense: true,
        ),
        items: [
          DropdownMenuItem<String?>(
            value: null,
            child: Text(l10n.cylinderConfigs_transmitterNone),
          ),
          for (final e in options)
            DropdownMenuItem<String?>(
              value: e.id,
              child: EquipmentDropdownLabel(
                item: e,
                label: labels[e.id],
                note: e.hasLeftKit || !e.isOwnGear
                    ? e.effectiveStatus.localizedName(l10n)
                    : null,
              ),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
