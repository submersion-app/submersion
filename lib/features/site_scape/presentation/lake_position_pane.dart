import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_lake_pane_body.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_dock.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_column.dart';

/// The page of a path without a site to place it at (issue #6203): the 3D
/// lake map when [position] lies in a lake of the lake pack, the build has
/// the lake map, this device can draw it and the lake's terrain can be
/// loaded; [fallback] otherwise.
class LakePositionPage extends ConsumerWidget {
  const LakePositionPage({
    super.key,
    required this.position,
    required this.playbackContext,
    required this.title,
    required this.fallback,
  });

  /// Where the path starts; null for one without a position.
  final FutureProvider<GeoPoint?> position;
  final SeascapePlaybackContext playbackContext;
  final String title;

  /// The whole page to show instead, with its own app bar.
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(lakeMapUsableProvider)) return fallback;
    // Both waited for: the fallback fetches terrain of its own, which would
    // be thrown away a frame later.
    final loading = Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(child: CircularProgressIndicator()),
    );
    final positionAsync = ref.watch(this.position);
    if (!positionAsync.hasSettled) return loading;
    // The value kept through a reload, as for the lake below.
    final position = positionAsync.hasValue ? positionAsync.value : null;
    if (position == null) return fallback;
    final lakeAsync = ref.watch(positionLakeProvider(position));
    if (!lakeAsync.hasSettled) return loading;
    final lake = lakeAsync.value;
    // Its pack lake, unless that lake's terrain could not be loaded; else,
    // where this build offers it, the sea terrain of the position.
    SceneGround? ground;
    if (lake != null && !ref.watch(lakeTerrainUnavailableProvider(lake.id))) {
      ground = LakeGround(lake);
    } else if (ref.watch(seaTerrainOfferedProvider)) {
      final seaAsync = ref.watch(seaGroundAtProvider(position));
      if (!seaAsync.hasSettled) return loading;
      ground = seaAsync.value;
    }
    if (ground == null) return fallback;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: LakePositionPane(
        position: position,
        ground: ground,
        playbackContext: playbackContext,
      ),
    );
  }
}

/// One dive's or route's path in the lake around [position]: what
/// `SiteTerrainPane` shows for a site in a lake, without what only a site
/// has (features, its own exaggeration).
class LakePositionPane extends ConsumerStatefulWidget {
  const LakePositionPane({
    super.key,
    required this.position,
    required this.ground,
    required this.playbackContext,
  });

  final GeoPoint position;
  final SceneGround ground;
  final SeascapePlaybackContext playbackContext;

  @override
  ConsumerState<LakePositionPane> createState() => _LakePositionPaneState();
}

class _LakePositionPaneState extends ConsumerState<LakePositionPane>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _scrub = ValueNotifier(0);
  final ValueNotifier<SiteTerrainDockSize?> _dock = ValueNotifier(null);
  final LakeHomeRequests _home = LakeHomeRequests();
  bool _chartMode = false;
  late final ScenePlayer _player = ScenePlayer(
    vsync: this,
    duration: const Duration(seconds: 45),
    position: _scrub,
  );

  @override
  void dispose() {
    _player.dispose();
    _scrub.dispose();
    _dock.dispose();
    _home.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playbackContext = widget.playbackContext;
    return Stack(
      fit: StackFit.expand,
      children: [
        SiteLakePaneBody(
          subject: LakePositionSubject(
            widget.position,
            path: switch (playbackContext) {
              DivePlaybackContext(:final diveId) => (
                pathId: diveId,
                source: PathOverlaySource.dive,
              ),
              NavTrackPlaybackContext(:final trackId) => (
                pathId: trackId,
                source: PathOverlaySource.navTrack,
              ),
            },
          ),
          ground: widget.ground,
          visible: ref.watch(
            settingsProvider.select(
              (s) => s.seascapeAppearance.visibleOverlays,
            ),
          ),
          scrub: _scrub,
          dock: _dock,
          chartMode: _chartMode,
          playbackContext: playbackContext,
          player: _player,
          onNoPath: _player.stop,
          homeRequests: _home,
          chips: (hasLinkedRoute) => SiteTerrainOverlayChips(
            playbackContext: playbackContext,
            hasLinkedRoute: hasLinkedRoute,
            // The one path here is the one played back, always drawn.
            hasPaths: false,
            hasFeatures: false,
          ),
        ),
        Positioned(
          top: Spacing.s8,
          right: Spacing.s8,
          child: SiteTerrainDock(
            leadingActions: const [],
            ownActions: true,
            chartMode: _chartMode,
            onSize: (size) => _dock.value = (size: size, withOwnActions: true),
            onAppearance: () => showTerrainAppearanceSheet(
              context,
              isolatePaths: true,
              lakeRenderer: true,
              automaticExaggeration: 1.0,
            ),
            onChartMode: (chart) => setState(() => _chartMode = chart),
            onHome: _home.goHome,
          ),
        ),
      ],
    );
  }
}
