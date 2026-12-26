import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/manifest_mode_panel.dart';
import 'package:submersion/features/media/presentation/widgets/manifest_subscription_card.dart';
import 'package:submersion/features/media/presentation/widgets/synology_photos_logo.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where Settings -> Media sources -> Synology Photos leads.
const String kSynologyAlbumsLocation = '/settings/media-sources/synology';

/// Settings -> Media sources -> Synology Photos (issue #5984): what the
/// source does, how to share an album, the subscribed shared albums and
/// "Add album". The albums are the manifest subscriptions whose link is a
/// Synology share; Network sources lists the other feeds.
class SynologyAlbumsPage extends StatelessWidget {
  const SynologyAlbumsPage({super.key});

  /// The logo beside the description, larger than a row's icon.
  static const double _logoSize = 40;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_synology_title)),
      body: ListView(
        padding: const EdgeInsets.all(Spacing.s16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SynologyPhotosLogo(size: _logoSize),
              const SizedBox(width: Spacing.s16),
              Expanded(
                child: Text(
                  l10n.settings_synology_description,
                  style: textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.s16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settings_synology_howToTitle,
                    style: textTheme.titleSmall,
                  ),
                  const SizedBox(height: Spacing.s8),
                  Text(
                    l10n.settings_synology_howToSteps,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Spacing.s16),
          const ManifestSubscriptionCard(
            kind: SubscriptionListKind.synologyAlbums,
          ),
          const SizedBox(height: Spacing.s16),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: const Key('synologyAddAlbum'),
              icon: const Icon(Icons.add),
              label: Text(l10n.settings_synology_addAlbum),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SynologyAddAlbumPage(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Adds a shared Synology Photos album: the manifest panel, which already
/// reads shares, asks for their password and previews them, worded for a
/// share link.
class SynologyAddAlbumPage extends ConsumerStatefulWidget {
  const SynologyAddAlbumPage({super.key});

  @override
  ConsumerState<SynologyAddAlbumPage> createState() =>
      _SynologyAddAlbumPageState();
}

class _SynologyAddAlbumPageState extends ConsumerState<SynologyAddAlbumPage> {
  @override
  void initState() {
    super.initState();
    // The panel's state outlives it: start empty, not with what this page
    // last read.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(synologyAddAlbumTabProvider.notifier).reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.media_synologyAdd_title)),
      body: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: ManifestModePanel(
          tabProvider: synologyAddAlbumTabProvider,
          urlLabel: l10n.media_synologyAdd_linkLabel,
          urlHint: 'https://nas.example.com:5001/mo/sharing/...',
          idleHint: l10n.media_synologyAdd_idle,
          fetchLabel: l10n.media_synologyAdd_read,
          // An album is added to be kept up to date, and only a share
          // link belongs on this page.
          alwaysSubscribe: true,
          notAShareMessage: l10n.media_synologyAdd_notAShare,
          // Back to the list, which now shows the album; the import's
          // message stays on screen there.
          onImported: () {
            if (mounted) Navigator.of(context).maybePop();
          },
        ),
      ),
    );
  }
}
