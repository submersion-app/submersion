import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/lake_map/presentation/providers/ground_terrain.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/site_scape/presentation/path_provenance_chip.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_column.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The body of `SiteTerrainPane` for a site the lake renderer draws (in a
/// lake of the lake pack, issue #5327, or at sea, issue #6236), and of
/// `LakePositionPane` for a dive without a site (issue #6203): the ground
/// drawn by the lake renderer, the pane's overlay chips, and, when a dive
/// or route is played back, its timeline.
///
/// The pane owns the overlay set, the timeline and the docked controls; this
/// draws them. What a view reports (a device that cannot draw at all, a
/// terrain that would not load) is recorded by `reportGroundStatus`, and
/// the pane falls back to its seascape.
class SiteLakePaneBody extends ConsumerWidget {
  const SiteLakePaneBody({
    super.key,
    required this.subject,
    required this.ground,
    required this.visible,
    required this.scrub,
    required this.dock,
    required this.chips,
    this.playbackContext,
    this.player,
    this.onNoPath,
    this.homeRequests,
    this.insideScrollingPage = false,
    this.chartMode = false,
  });

  final LakeSceneSubject subject;

  /// What the scene stands on: a lake of the pack, or a place at sea.
  final SceneGround ground;
  final Set<SceneOverlay> visible;
  final ValueListenable<double> scrub;

  /// The pane's docked card, which the captions keep clear of.
  final ValueListenable<SiteTerrainDockSize?> dock;

  /// The pane's overlay chips; `hasLinkedRoute` adds the measured-route
  /// toggle for a dive.
  final Widget Function(bool hasLinkedRoute) chips;
  final SeascapePlaybackContext? playbackContext;
  final ScenePlayer? player;

  /// Called when the played-back dive turns out to have no usable path, or
  /// one that cannot be read: the timeline then has nothing to move along.
  final VoidCallback? onNoPath;

  /// The pane's way back to the start view.
  final Listenable? homeRequests;
  final bool insideScrollingPage;

  /// Straight from above instead of in 3D (issue #6205).
  final bool chartMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activePath = subject.activePath;
    final activeAsync = activePath == null ? null : ref.watch(activePath);
    if (activePath != null) {
      ref.listen(activePath, (_, next) {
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
                key: ValueKey(('siteLakeScene', subject.place, ground.id)),
                subject: subject,
                ground: ground,
                visible: visible,
                scrub: scrub,
                homeRequests: homeRequests,
                insideScrollingPage: insideScrollingPage,
                chart: chartMode,
                // A device that cannot draw it, or a terrain that would not
                // load: the pane then shows its seascape instead.
                onStatus: (status, drawn) =>
                    reportGroundStatus(ref, ground, drawn, status),
              ),
              // As in the seascape: only a dive has a provenance to caption
              // (a route IS the recorded path), and one with no usable path
              // says so instead of silently showing the site.
              if (playbackContext is DivePlaybackContext &&
                  (activeAsync?.hasSettled ?? false))
                SiteTerrainOverlayColumn(
                  dock: dock,
                  children: [
                    SeascapeCaptionChip(
                      label: active == null
                          ? context.l10n.dive3d_spatial_noPath
                          : pathProvenanceLabel(
                              context,
                              active.provenance,
                              active.sourceLabel,
                            ),
                    ),
                  ],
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
