import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/presentation/providers/surface_status_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Live Activity after a dive" (issue #5255): on this device only, and shown
/// only where iOS has Live Activities.
class LiveActivitySwitchTile extends ConsumerWidget {
  const LiveActivitySwitchTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final support = ref.watch(liveActivitySupportProvider).value;
    if (support == null || support == LiveActivitySupport.unsupported) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return SwitchListTile(
      title: Text(l10n.surfaceStatus_switch_title),
      // Still usable while iOS has them off: the choice then holds for when
      // the diver turns them on.
      subtitle: Text(
        support == LiveActivitySupport.offInSettings
            ? l10n.surfaceStatus_switch_offInSettings
            : l10n.surfaceStatus_switch_subtitle,
      ),
      value: ref.watch(liveActivityEnabledProvider),
      onChanged: (value) =>
          ref.read(liveActivityEnabledProvider.notifier).set(value),
    );
  }
}
