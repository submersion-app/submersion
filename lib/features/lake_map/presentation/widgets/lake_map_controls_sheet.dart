import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How the gestures work, and the three drag directions to reverse.
Future<void> showLakeMapControlsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => const LakeMapControlsSheet(),
    );

class LakeMapControlsSheet extends ConsumerWidget {
  const LakeMapControlsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final controls = ref.watch(lakeMapControlsNotifierProvider);
    final notifier = ref.read(lakeMapControlsNotifierProvider.notifier);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Spacing.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
              child: Text(
                l10n.lakeMap_controls_title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                Spacing.s8,
                Spacing.s16,
                Spacing.s8,
              ),
              child: Text(
                l10n.lakeMap_controls_help,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            SwitchListTile(
              key: const ValueKey('lakeMapInvertX'),
              title: Text(l10n.lakeMap_controls_invertX),
              value: controls.invertX,
              onChanged: (v) => notifier.update(controls.copyWith(invertX: v)),
            ),
            SwitchListTile(
              key: const ValueKey('lakeMapInvertY'),
              title: Text(l10n.lakeMap_controls_invertY),
              value: controls.invertY,
              onChanged: (v) => notifier.update(controls.copyWith(invertY: v)),
            ),
            SwitchListTile(
              key: const ValueKey('lakeMapInvertGrab'),
              title: Text(l10n.lakeMap_controls_invertGrab),
              value: controls.invertGrab,
              onChanged: (v) =>
                  notifier.update(controls.copyWith(invertGrab: v)),
            ),
          ],
        ),
      ),
    );
  }
}
