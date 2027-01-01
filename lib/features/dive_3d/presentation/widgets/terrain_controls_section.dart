import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The "Controls" section of the 3D views' settings sheet (issue #6207): how
/// the gestures work, and the three drag directions to reverse, one choice
/// for every 3D terrain view.
class TerrainControlsSection extends ConsumerWidget {
  const TerrainControlsSection({super.key, required this.lakeRenderer});

  /// Whether the view behind the sheet is the lake renderer, which flies
  /// through the lake; the seascape turns in place. Their gestures differ.
  final bool lakeRenderer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final controls = ref.watch(lakeMapControlsNotifierProvider);
    final notifier = ref.read(lakeMapControlsNotifierProvider.notifier);
    Widget reverse(
      String key,
      String title,
      bool value,
      LakeMapControls Function(bool on) change,
    ) => SwitchListTile(
      key: ValueKey(key),
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: (on) => notifier.update(change(on)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.lakeMap_controls_title, style: theme.textTheme.titleSmall),
        const SizedBox(height: Spacing.s8),
        Text(
          lakeRenderer
              ? l10n.lakeMap_controls_help
              : l10n.dive3d_seascape_controls_help,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: Spacing.s8),
        reverse(
          'lakeMapInvertX',
          l10n.lakeMap_controls_invertX,
          controls.invertX,
          (on) => controls.copyWith(invertX: on),
        ),
        reverse(
          'lakeMapInvertY',
          l10n.lakeMap_controls_invertY,
          controls.invertY,
          (on) => controls.copyWith(invertY: on),
        ),
        reverse(
          'lakeMapInvertGrab',
          l10n.lakeMap_controls_invertGrab,
          controls.invertGrab,
          (on) => controls.copyWith(invertGrab: on),
        ),
      ],
    );
  }
}
