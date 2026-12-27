import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_handle.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Switches [overlay] for every 3D terrain view and remembers it for the
/// active diver.
void setTerrainOverlay(
  WidgetRef ref,
  SceneOverlay overlay, {
  required bool on,
}) => unawaited(
  ref
      .read(settingsProvider.notifier)
      .updateSeascapeAppearance((a) => a.withOverlay(overlay, on: on)),
);

/// The overlay switches under `SiteTerrainPane`'s scene: paths, markers,
/// contours, steep walls and features, for the seascape and the lake
/// renderer alike. The choice is the diver's own, kept with their seascape
/// appearance and shared by every terrain view (issue #6202).
///
/// The switches fold away under a grip, so the terrain gets their room. On a
/// phone they start folded; the choice is remembered on the device.
///
/// [playbackContext] and [hasLinkedRoute] add the "show measured route"
/// toggle for the dive variant only (a route has no alternate path to
/// switch to -- it IS the recorded one).
class SiteTerrainOverlayChips extends ConsumerWidget {
  const SiteTerrainOverlayChips({
    super.key,
    this.playbackContext,
    this.hasLinkedRoute = false,
    this.hasPaths = true,
    this.hasFeatures = true,
    this.insideScrollingPage = false,
  });

  final SeascapePlaybackContext? playbackContext;
  final bool hasLinkedRoute;

  /// Whether the terrain can have features: they belong to a site, so a
  /// dive without one has none to switch (issue #6203).
  final bool hasFeatures;

  /// False where no dive or route is drawn: nothing to switch.
  final bool hasPaths;

  /// Leaves a swipe over the grip to the page around it.
  final bool insideScrollingPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final playbackContext = this.playbackContext;
    final visible = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance.visibleOverlays),
    );
    // The shorter side, so a phone held sideways counts as one.
    final open =
        ref.watch(overlayBarOpenProvider) ??
        MediaQuery.sizeOf(context).shortestSide >= 600;
    FilterChip chip(SceneOverlay overlay, String label) => FilterChip(
      label: Text(label),
      selected: visible.contains(overlay),
      onSelected: (on) => setTerrainOverlay(ref, overlay, on: on),
    );
    final switches = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        spacing: 8,
        children: [
          if (hasPaths)
            chip(SceneOverlay.paths, l10n.dive3d_seascape_overlay_paths),
          chip(SceneOverlay.markers, l10n.dive3d_overlay_markers),
          chip(SceneOverlay.contours, l10n.dive3d_seascape_overlay_contours),
          chip(SceneOverlay.steepWalls, l10n.dive3d_seascape_overlay_walls),
          if (hasFeatures)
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OverlayBarHandle(
          open: open,
          swipes: !insideScrollingPage,
          onChanged: (open) => unawaited(
            ref.read(overlayBarOpenProvider.notifier).setOpen(open),
          ),
        ),
        if (open) switches,
      ],
    );
  }
}
