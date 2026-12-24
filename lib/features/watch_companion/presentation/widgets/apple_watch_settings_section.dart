import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/watch_companion/presentation/providers/watch_link_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Apple Watch link's switch (issue #637), shown on an iPhone with a
/// watch paired. It names the diver the watch belongs to, who stays its
/// diver if the app switches profiles: the watch shows that diver's surface
/// interval, no-fly time and sites, and its marks go to that diver's dives.
class AppleWatchSettingsSection extends ConsumerWidget {
  const AppleWatchSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(deviceCapabilitiesProvider).watchCompanion) {
      return const SizedBox.shrink();
    }
    final status = ref.watch(watchLinkStatusProvider).value;
    if (status == null || !status.paired) return const SizedBox.shrink();

    final l10n = context.l10n;
    final theme = Theme.of(context);
    final boundId = ref.watch(watchLinkSettingsProvider);
    final divers = ref.watch(allDiversProvider).value ?? const [];
    final boundName = divers.where((d) => d.id == boundId).firstOrNull?.name;
    final lastPushed = ref.watch(watchLinkLastPushedProvider);
    // Watched here, in build: the builder below runs on its own.
    final formatter = ref.watch(unitFormatterProvider);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Future<void> toggle(bool on) async {
      final notifier = ref.read(watchLinkSettingsProvider.notifier);
      if (!on) return notifier.disable();
      final diverId = ref.read(currentDiverIdProvider);
      if (diverId != null) await notifier.enable(diverId);
    }

    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s16),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.watch_outlined),
              value: boundId != null,
              title: Text(l10n.settings_appleWatch_link_title),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.settings_appleWatch_link_subtitle),
                  if (boundId != null && boundName != null)
                    Text(l10n.settings_appleHealth_boundDiver(boundName)),
                ],
              ),
              onChanged: toggle,
            ),
            if (!status.appInstalled)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(l10n.settings_appleWatch_notInstalled),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (boundId != null && lastPushed != null)
                    ValueListenableBuilder<DateTime?>(
                      valueListenable: lastPushed,
                      builder: (context, at, _) => at == null
                          ? const SizedBox.shrink()
                          : Text(
                              l10n.settings_appleWatch_lastUpdated(
                                formatter.formatDateTime(at, l10n: l10n),
                              ),
                              style: caption,
                            ),
                    ),
                  Text(
                    l10n.settings_appleWatch_notADiveComputer,
                    style: caption,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
