import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/site_scape/presentation/dock_aware_overlay.dart';
import 'package:submersion/features/site_scape/presentation/path_provenance_chip.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The body of `SiteTerrainPane` for a site in a lake of the lake pack
/// (issue #5327): the site drawn by the lake renderer, the pane's overlay
/// chips, and, when a dive or route is played back, its timeline.
///
/// The pane owns the overlay set, the timeline and the docked controls; this
/// draws them. A device that cannot draw the lake is recorded app-wide
/// ([lakeRendererUnsupportedProvider]), and the pane falls back to its
/// seascape.
class SiteLakePaneBody extends ConsumerWidget {
  const SiteLakePaneBody({
    super.key,
    required this.siteId,
    required this.water,
    required this.visible,
    required this.scrub,
    required this.dock,
    required this.chips,
    this.activePathRequest,
    this.playbackContext,
    this.player,
    this.onNoPath,
    this.onFailed,
    this.onRecovered,
    this.insideScrollingPage = false,
  });

  final String siteId;
  final LakeWater water;
  final Set<SceneOverlay> visible;
  final ValueListenable<double> scrub;

  /// The pane's docked controls, which the caption is laid out around.
  final ValueListenable<DockMeasure?> dock;

  /// The pane's overlay chips; `hasLinkedRoute` adds the measured-route
  /// toggle for a dive.
  final Widget Function(bool hasLinkedRoute) chips;
  final SiteActivePathOverlayRequest? activePathRequest;
  final SeascapePlaybackContext? playbackContext;
  final ScenePlayer? player;

  /// Called when the played-back dive turns out to have no usable path, or
  /// one that cannot be read: the timeline then has nothing to move along.
  final VoidCallback? onNoPath;

  /// Called when the lake's terrain cannot be read (offline, the archive
  /// never fetched): the pane may hand over to its seascape.
  final VoidCallback? onFailed;

  /// Called when the lake's terrain is on screen, after a failure too (the
  /// view keeps retrying, or the diver retried): the pane then keeps it.
  final VoidCallback? onRecovered;
  final bool insideScrollingPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = activePathRequest;
    final activeAsync = request == null
        ? null
        : ref.watch(lakeActivePathProvider(request));
    if (request != null) {
      ref.listen(lakeActivePathProvider(request), (_, next) {
        if (next.hasSettled && next.value == null) onNoPath?.call();
      });
    }
    final active = activeAsync?.value;
    final player = this.player;
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              SiteLakeScene(
                key: ValueKey('siteLakeScene_$siteId'),
                siteId: siteId,
                water: water,
                visible: visible,
                scrub: scrub,
                activePath: request,
                insideScrollingPage: insideScrollingPage,
                onStatus: (status) {
                  if (status == LakeViewStatus.unsupported) {
                    ref.read(lakeRendererUnsupportedProvider.notifier).state =
                        true;
                  } else if (status == LakeViewStatus.failed) {
                    onFailed?.call();
                  } else if (status == LakeViewStatus.ready) {
                    onRecovered?.call();
                  }
                },
              ),
              // As the seascape captions it: whether a dive's path was
              // recorded or is an estimate, or that it has none. A route IS
              // the recorded path.
              if (playbackContext is DivePlaybackContext &&
                  (activeAsync?.hasSettled ?? false))
                DockAwareOverlay(
                  dock: dock,
                  child: SeascapeCaptionChip(
                    label: active == null
                        ? context.l10n.dive3d_spatial_noPath
                        : pathProvenanceLabel(
                            context,
                            active.provenance,
                            active.sourceLabel,
                          ),
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              chips(active?.hasLinkedRoute ?? false),
              if (player != null && active != null)
                ScenePlayerBar(player: player),
            ],
          ),
        ),
      ],
    );
  }
}
