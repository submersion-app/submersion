import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_section_helpers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// The Haptics group at the end of Settings > Notifications (issue #5715): a
/// header over the switch. Only the iOS and Android apps give haptic
/// feedback, so elsewhere the group, header and all, is absent.
class HapticFeedbackSettingsGroup extends StatelessWidget {
  const HapticFeedbackSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    if (!AppHaptics.platformSupported) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        buildSettingsSectionHeader(
          context,
          context.l10n.settings_notifications_header_haptics,
        ),
        const SizedBox(height: 8),
        const Card(child: HapticFeedbackTile()),
      ],
    );
  }
}

/// The Notifications section's subtitle in the settings list: it names
/// haptics only where the Haptics group shows.
String notificationsSectionSubtitle(BuildContext context) =>
    AppHaptics.platformSupported
    ? context.l10n.settings_section_notifications_subtitle_haptics
    : context.l10n.settings_section_notifications_subtitle;

/// The switch that turns the app's haptic feedback on or off (issue #5715).
class HapticFeedbackTile extends ConsumerWidget {
  const HapticFeedbackTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      settingsProvider.select((s) => s.hapticFeedbackEnabled),
    );
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const Icon(Icons.vibration),
      title: Text(l10n.settings_notifications_hapticFeedback),
      subtitle: Text(l10n.settings_notifications_hapticFeedback_subtitle),
      value: enabled,
      onChanged: ref.read(settingsProvider.notifier).setHapticFeedbackEnabled,
    );
  }
}
