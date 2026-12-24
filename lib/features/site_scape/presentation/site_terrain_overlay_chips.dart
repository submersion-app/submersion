import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The overlay switches under `SiteTerrainPane`'s scene: paths, markers,
/// contours, steep walls and features, for the seascape and the lake
/// renderer alike.
///
/// [playbackContext] and [hasLinkedRoute] add the "show measured route"
/// toggle for the dive variant only (a route has no alternate path to
/// switch to -- it IS the recorded one).
class SiteTerrainOverlayChips extends ConsumerWidget {
  const SiteTerrainOverlayChips({
    super.key,
    required this.visible,
    required this.onChanged,
    this.playbackContext,
    this.hasLinkedRoute = false,
  });

  final Set<SceneOverlay> visible;

  /// Switches [SceneOverlay] on or off.
  final void Function(SceneOverlay overlay, bool on) onChanged;
  final SeascapePlaybackContext? playbackContext;
  final bool hasLinkedRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final playbackContext = this.playbackContext;
    FilterChip chip(SceneOverlay overlay, String label) => FilterChip(
      label: Text(label),
      selected: visible.contains(overlay),
      onSelected: (on) => onChanged(overlay, on),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        spacing: 8,
        children: [
          chip(SceneOverlay.paths, l10n.dive3d_seascape_overlay_paths),
          chip(SceneOverlay.markers, l10n.dive3d_overlay_markers),
          chip(SceneOverlay.contours, l10n.dive3d_seascape_overlay_contours),
          chip(SceneOverlay.steepWalls, l10n.dive3d_seascape_overlay_walls),
          chip(SceneOverlay.features, l10n.siteFeature_sectionTitle),
          if (playbackContext is DivePlaybackContext && hasLinkedRoute)
            FilterChip(
              key: const ValueKey('spatial-site-show-route-toggle'),
              label: Text(l10n.dive3d_seascape_showUnderwaterTrack),
              selected: ref.watch(
                showMeasuredRouteProvider(playbackContext.diveId),
              ),
              onSelected: (on) =>
                  ref
                          .read(
                            showMeasuredRouteProvider(
                              playbackContext.diveId,
                            ).notifier,
                          )
                          .state =
                      on,
            ),
        ],
      ),
    );
  }
}
