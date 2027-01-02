import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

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

/// Notes under a layer's switch, in the legend's muted small text: what a
/// diver must know while the layer is on and cannot be left to the legend
/// alone. On a phone the legend starts closed, and an open card replaces
/// it on any device, so a caveat, or the reason a layer is drawing
/// nothing, is said here as well, at the switch that turned the layer on.
Widget mapOptionNotes(
  BuildContext context, {
  required Key key,
  required List<String> notes,
}) {
  final theme = Theme.of(context);
  final muted = theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
  return Padding(
    key: key,
    padding: const EdgeInsets.fromLTRB(Spacing.s16, 0, Spacing.s16, Spacing.s8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, note) in notes.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Spacing.s2),
            child: Text(note, style: muted),
          ),
      ],
    ),
  );
}
