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
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground_choice.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_lake_pane_body.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_dock.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_column.dart';

/// The page of a path without a site to place it at (issue #6203): the
/// lake renderer when [position] lies in a lake of the lake pack or has a
/// sea terrain (see `positionSceneGroundProvider`), the build has the lake
/// map, this device can draw it and the terrain can be loaded; [fallback]
/// otherwise.
class LakePositionPage extends ConsumerStatefulWidget {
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
  ConsumerState<LakePositionPage> createState() => _LakePositionPageState();
}

class _LakePositionPageState extends ConsumerState<LakePositionPage> {
  /// Whether the page has shown anything but the loading page yet.
  bool _opened = false;

  /// The position shown last; null for a path without one.
  ///
  /// Its view stays, as [_opened] does, while the ground of another position
  /// is looked up: "Show underwater track" moves a dive between its track's
  /// start and its GPS entry, and a loading page in between would end the
  /// view, with its timeline and playback.
  GeoPoint? _shown;

  @override
  void didUpdateWidget(LakePositionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another dive or route: what the last one showed is not its own.
    if (widget.position != oldWidget.position) {
      _opened = false;
      _shown = null;
    }
  }

  /// The pack lake of [position], or its sea terrain (see
  /// [positionSceneGroundProvider]).
  AsyncValue<SceneGround?> _watchGround(GeoPoint? position) => position == null
      ? const AsyncData(null)
      : ref.watch(positionSceneGroundProvider(position));

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(lakeMapUsableProvider)) return widget.fallback;
    // Both waited for: the fallback fetches terrain of its own, which would
    // be thrown away a frame later.
    final loading = Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: const Center(child: CircularProgressIndicator()),
    );
    final positionAsync = ref.watch(widget.position);
    if (!positionAsync.hasSettled) return loading;
    // The value kept through a reload, as the ground below is.
    var position = positionAsync.hasValue ? positionAsync.value : null;
    var groundAsync = _watchGround(position);
    if (groundAsync.hasValue) {
      _opened = true;
      _shown = position;
    } else if (_opened) {
      // Watched on, not remembered: a view that fails meanwhile still gives
      // way, and a lake that failed is known to have for the next position.
      position = _shown;
      groundAsync = _watchGround(position);
    }
    // Also for a position shown already, whose lake failed and whose sea
    // terrain is looked up now: its view has nothing to show.
    if (!groundAsync.hasValue) return loading;
    final ground = groundAsync.value;
    if (position == null || ground == null) return widget.fallback;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: LakePositionPane(
        position: position,
        ground: ground,
        playbackContext: widget.playbackContext,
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
