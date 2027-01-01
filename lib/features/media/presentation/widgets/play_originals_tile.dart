import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// When a video from a photo server opens at its original (issue #6158).
/// Hidden on a device that has no such videos.
class PlayOriginalsTile extends ConsumerWidget {
  const PlayOriginalsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(serverVideosHereProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return ListTile(
      leading: const Icon(Icons.high_quality_outlined),
      title: LabelWithControl(
        label: Text(l10n.settings_playOriginals_title),
        // Its natural width where that fits, else the width there is.
        control: IntrinsicWidth(
          child: DropdownButton<PlayOriginals>(
            key: const ValueKey('play_originals'),
            value: ref.watch(playOriginalsProvider),
            isExpanded: true,
            underline: const SizedBox(),
            onChanged: (choice) {
              if (choice == null) return;
              ref.read(playOriginalsProvider.notifier).set(choice);
            },
            items: [
              for (final choice in PlayOriginals.values)
                DropdownMenuItem(
                  value: choice,
                  child: Text(
                    switch (choice) {
                      PlayOriginals.never => l10n.settings_playOriginals_never,
                      PlayOriginals.onWifi =>
                        l10n.settings_playOriginals_onWifi,
                      PlayOriginals.always =>
                        l10n.settings_playOriginals_always,
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
      subtitle: Text(l10n.settings_playOriginals_description),
    );
  }
}
