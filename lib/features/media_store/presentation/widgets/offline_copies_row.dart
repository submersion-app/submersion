import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where the copies kept on this device stand, on Photos and videos (issue
/// #5443). Opens the Offline page.
///
/// With both switches off it reads "Off" and asks nothing more, so the
/// page's other readers (the keeper, the summary) are not built for it.
class OfflineCopiesRow extends ConsumerWidget {
  const OfflineCopiesRow({super.key});

  static const location = '/settings/photos-media/offline';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(offlineCopiesSettingsProvider);
    String? subtitle;
    if (settings != null) {
      if (!settings.videos && !settings.photos) {
        subtitle = l10n.settings_offline_rowOff;
      } else {
        final summary = ref.watch(offlineCopiesSummaryProvider).value;
        if (summary != null) {
          subtitle = settings.videos && settings.photos
              ? l10n.settings_offline_rowVideosAndPhotos(
                  summary.videosKept,
                  summary.videosWanted,
                )
              : settings.videos
              ? l10n.settings_offline_rowVideos(
                  summary.videosKept,
                  summary.videosWanted,
                )
              : l10n.settings_offline_rowPhotos(
                  summary.photosKept,
                  summary.photosWanted,
                );
        }
      }
    }
    return ListTile(
      leading: const Icon(Icons.offline_pin_outlined),
      title: Text(l10n.settings_offline_title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.pushSettingsPage(location),
    );
  }
}
