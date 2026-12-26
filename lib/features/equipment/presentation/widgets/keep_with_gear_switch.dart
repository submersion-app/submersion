import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Whether gear the diver does not own is kept with their own (issue #3326):
/// on, it is in the gear list, sets and trips; off, only a dive offers it.
class KeepWithGearSwitch extends StatelessWidget {
  const KeepWithGearSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(context.l10n.equipment_edit_keepWithMyGear),
    subtitle: Text(context.l10n.equipment_edit_keepWithMyGear_caption),
    value: value,
    onChanged: onChanged,
  );
}
