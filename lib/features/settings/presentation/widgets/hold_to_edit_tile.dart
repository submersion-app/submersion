import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The switch in Settings > App Security that lets holding a list row or
/// record card open it for editing (issue #5732). The hold skips the lock
/// that keeps records from being changed by accident, so it is off until the
/// diver turns it on.
class HoldToEditTile extends ConsumerWidget {
  const HoldToEditTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      settingsProvider.select((s) => s.holdToEditEnabled),
    );
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const Icon(Icons.touch_app_outlined),
      title: Text(l10n.settings_security_holdToEdit),
      subtitle: Text(l10n.settings_security_holdToEdit_subtitle),
      value: enabled,
      onChanged: ref.read(settingsProvider.notifier).setHoldToEditEnabled,
    );
  }
}
