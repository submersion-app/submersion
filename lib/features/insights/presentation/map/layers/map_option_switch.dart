import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// An on/off option of a layer, shown under the layer's switch while the
/// layer is on (issue #6306): "Distance rings", "Include info-level".
/// Dense, and indented as the layers panel's other option rows are, so it
/// reads as belonging to the layer above it.
Widget mapOptionSwitch(
  BuildContext context, {
  required Key key,
  required String label,
  required bool value,
  required ValueChanged<bool> onChanged,
}) => SwitchListTile(
  key: key,
  dense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
  title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
  value: value,
  onChanged: onChanged,
);
