import 'package:flutter/material.dart';

/// An on/off option of a layer, shown under the layer's switch while the
/// layer is on (issue #6306): "Distance rings", "Include info-level".
/// Dense, so it reads as belonging to the layer above it, and padded as
/// that layer's own row is (the list tile theme's padding, never one set
/// here), so the two switches line up in either reading direction.
Widget mapOptionSwitch(
  BuildContext context, {
  required Key key,
  required String label,
  required bool value,
  required ValueChanged<bool> onChanged,
}) => SwitchListTile(
  key: key,
  dense: true,
  title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
  value: value,
  onChanged: onChanged,
);
