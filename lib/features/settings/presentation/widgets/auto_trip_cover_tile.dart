import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Automatic trip photo switch (issue #6062): whether a trip with no
/// chosen cover shows one of its own photos at the top of its page.
class AutoTripCoverTile extends ConsumerWidget {
  const AutoTripCoverTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    secondary: const Icon(Icons.photo_outlined),
    title: Text(context.l10n.settings_appearance_autoTripCover),
    subtitle: Text(context.l10n.settings_appearance_autoTripCover_subtitle),
    value: ref.watch(autoTripCoverProvider),
    onChanged: ref.read(settingsProvider.notifier).setAutoTripCover,
  );
}
