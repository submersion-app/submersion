import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';

/// The switch that turns the app's haptic feedback on or off (issue #5715).
///
/// Only the iOS and Android apps give haptic feedback, so callers show it
/// only where `AppHaptics.platformSupported` holds.
class HapticFeedbackTile extends ConsumerWidget {
  const HapticFeedbackTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      settingsProvider.select((s) => s.hapticFeedbackEnabled),
    );
    final l10n = context.l10n;
    return SwitchListTile(
      secondary: const FeatureAccentIcon(
        Icons.vibration,
        featureId: 'settings-appearance',
        surface: AccentSurface.list,
      ),
      title: Text(l10n.settings_appearance_hapticFeedback),
      subtitle: Text(l10n.settings_appearance_hapticFeedback_subtitle),
      value: enabled,
      onChanged: ref.read(settingsProvider.notifier).setHapticFeedbackEnabled,
    );
  }
}
