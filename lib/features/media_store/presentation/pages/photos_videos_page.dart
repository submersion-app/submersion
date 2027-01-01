import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_icon.dart';
import 'package:submersion/features/media/presentation/widgets/play_originals_tile.dart';
import 'package:submersion/features/media_store/presentation/providers/photos_copies_provider.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_row.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_advanced_section.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_moved_copies_notice.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_status_line.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_upload_settings.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_using_row.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_section_helpers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/domain/data_health/media_health.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_marked_title.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';

/// Photos & videos (spec section 8.3): where copies are kept and what is
/// true of them, how uploads run, where photos come from, species
/// identification, then Advanced.
/// It replaces the Photos & Media hub and the Media Storage page.
class PhotosVideosPage extends ConsumerWidget {
  const PhotosVideosPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final attached = ref.watch(photosCopiesProvider).value?.attached ?? false;
    // Looks for ffmpeg again on Linux, so the species identification row
    // speaks of videos once it is installed (#5195).
    ref.watch(linuxFfmpegCheckProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_photosVideos_title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _header(context, l10n.settings_photos_cloudHeader),
          const PhotosMovedCopiesNotice(),
          const PhotosUsingRow(),
          const PhotosStatusLine(),
          // Copies kept on this device for offline use (issue #5443): every
          // platform that keeps media, attached or not.
          if (ref.watch(deviceCapabilitiesProvider).mediaAttach)
            const OfflineCopiesRow(key: ValueKey('photos-offline-row')),
          // Keyed, like the Advanced section below: the list matches its
          // children by key, so attaching or detaching (which adds or drops
          // this row) cannot hand a later sibling's State to another.
          if (attached)
            const PhotosUploadSettings(key: ValueKey('photos-upload-settings')),
          _header(context, l10n.settings_photos_sourcesHeader),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            // Marked while a photo service's sign-in waits (#4561) or an
            // Immich server refused or failed its last check here.
            title: HealthMarkedTitle(
              title: Text(l10n.settings_photos_library),
              feature: DataFeature.media,
              // And while a shared Synology album wants its password or
              // failed (issue #5984), listed on Media sources.
              reasons: const {
                HealthReason.mediaFinishSetup,
                HealthReason.mediaImmichKeyRejected,
                HealthReason.mediaImmichFailing,
                HealthReason.mediaSubscriptionNeedsPassword,
                HealthReason.mediaSubscriptionFailing,
              },
              subjectIds: const {
                mediaSetupLightroom,
                mediaSetupImmich,
                mediaSetupSynology,
              },
            ),
            subtitle: Text(l10n.settings_photosMedia_photoSources_subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.pushSettingsPage('/settings/media-sources'),
          ),
          const PlayOriginalsTile(key: ValueKey('photos-play-originals')),
          // Only where species identification runs (issue #4668), under its
          // own header: it is not a source of photos (issue #4773).
          if (marineLifeIdEnabled) ...[
            _header(context, l10n.settings_photos_speciesHeader),
            ListTile(
              key: const ValueKey('photos-marine-life-identification'),
              leading: Icon(iconForSpeciesCategory(SpeciesCategory.fish)),
              title: Text(l10n.settings_speciesId_title),
              subtitle: Text(
                visionVideoRuns(defaultTargetPlatform)
                    ? l10n.settings_speciesId_entrySubtitle
                    : l10n.settings_speciesId_entrySubtitlePhotos,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.pushSettingsPage(
                '/settings/marine-life-identification',
              ),
            ),
          ],
          // Its State holds any export, verify or backfill in flight, which
          // must survive the upload settings above appearing or going.
          PhotosAdvancedSection(
            key: const ValueKey('photos-advanced-section'),
            attached: attached,
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: buildSettingsSectionHeader(context, text),
  );
}
