import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_controls_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The 3D lake map of one lake pack water (issue #5327): free flight over
/// its bed and shore, the diver's own dive sites in it, the depth legend and
/// the data credit.
class LakeMapPage extends ConsumerStatefulWidget {
  const LakeMapPage({super.key, required this.waterId});

  final String waterId;

  @override
  ConsumerState<LakeMapPage> createState() => _LakeMapPageState();
}

class _LakeMapPageState extends ConsumerState<LakeMapPage> {
  final _HomeRequests _home = _HomeRequests();
  LakeViewStatus _status = LakeViewStatus.starting;

  /// Bumped by the retry after the first tiles failed: a new view starts
  /// over with fresh readers and no backoff.
  int _attempt = 0;

  @override
  void dispose() {
    _home.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final water = ref.watch(lakeWaterProvider(widget.waterId));
    final repository = ref.watch(lakeTileRepositoryProvider);
    final manifest = ref.watch(lakeScreenManifestProvider).value;
    final title = water.value?.name ?? l10n.lakeMap_title;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.home_outlined),
            tooltip: l10n.lakeMap_action_home,
            onPressed: _status == LakeViewStatus.ready ? _home.request : null,
          ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: l10n.lakeMap_controls_title,
            onPressed: () => showLakeMapControlsSheet(context),
          ),
        ],
      ),
      body: _content(context, water, repository, manifest),
    );
  }

  /// Keeps the view while a provider reloads (a reload is loading with the
  /// old value still there): switching to a spinner would tear the view down
  /// and lose the camera and every loaded tile.
  Widget _content(
    BuildContext context,
    AsyncValue<LakeWater?> water,
    AsyncValue<LakeTileRepository?> repository,
    LakePackManifest? manifest,
  ) {
    final l10n = context.l10n;
    if (water.hasValue && repository.hasValue) {
      final w = water.value;
      final r = repository.value;
      if (w == null || r == null) {
        return LakeMapMessage(text: l10n.lakeMap_error_noPack);
      }
      return _body(
        context,
        w,
        r,
        manifest == null ? const <LakeSource>[] : lakeSourcesOf(manifest, w),
      );
    }
    // A retry keeps the old error while it runs: that is the spinner's turn.
    bool failed(AsyncValue<Object?> v) => v.hasError && !v.isLoading;
    if (failed(water) || failed(repository)) {
      return LakeMapMessage(
        text: l10n.lakeMap_error_load,
        onRetry: () {
          // Reload what failed, down to its source: the repository waits on
          // the cache and the offline store, and an error there would come
          // back unchanged otherwise.
          if (water.hasError) ref.invalidate(lakeScreenManifestProvider);
          if (repository.hasError) {
            ref
              ..invalidate(lakeTileCacheProvider)
              ..invalidate(lakeOfflineStoreProvider)
              ..invalidate(lakeTileRepositoryProvider);
          }
        },
      );
    }
    return const Center(child: CircularProgressIndicator());
  }

  Widget _body(
    BuildContext context,
    LakeWater water,
    LakeTileRepository repository,
    List<LakeSource> sources,
  ) {
    final controls = ref.watch(lakeMapControlsNotifierProvider);
    final sites = ref.watch(lakeSitesProvider(water.id)).value ?? const [];
    final markers = [
      for (final site in sites)
        if (site.location case final location?)
          LakeMarker(
            id: site.id,
            label: site.name,
            longitude: location.longitude,
            latitude: location.latitude,
          ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        LakeTerrainView(
          key: ValueKey(
            'lakeTerrain_${water.id}_${water.asset.sha256}_$_attempt',
          ),
          water: water,
          readTile: (z, x, y) => repository.tile(water, z, x, y),
          rejectTile: (z, x, y) => repository.forget(water, z, x, y),
          pool: ref.read(lakeMeshPoolProvider.future),
          controls: controls,
          markers: markers,
          homeRequests: _home,
          onStatus: (s) => setState(() => _status = s),
          markerBuilder: (context, marker) => LakeSiteMarker(
            label: marker.label,
            onTap: () => context.push('/sites/${marker.id}'),
          ),
        ),
        if (_status == LakeViewStatus.starting)
          const Center(child: CircularProgressIndicator()),
        if (_status == LakeViewStatus.unsupported)
          LakeMapMessage(text: context.l10n.lakeMap_error_unsupported),
        // The archive did not answer: say so instead of an empty sky.
        if (_status == LakeViewStatus.failed)
          LakeMapMessage(
            text: context.l10n.lakeMap_error_load,
            onRetry: () => setState(() {
              _attempt++;
              _status = LakeViewStatus.starting;
            }),
          ),
        // Both let touches and the wheel through to the terrain: there is
        // nothing to tap on them, and a drag may well start there.
        if (_status == LakeViewStatus.ready) ...[
          const Positioned(
            right: Spacing.s8,
            top: Spacing.s8,
            child: IgnorePointer(child: SafeArea(child: LakeMapLegend())),
          ),
          // Bound on both sides, so a long credit wraps instead of running
          // off the screen.
          Positioned(
            left: Spacing.s8,
            right: Spacing.s8,
            bottom: Spacing.s8,
            child: IgnorePointer(
              child: SafeArea(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  heightFactor: 1,
                  child: LakeMapAttribution(sources: sources),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Asks the view to put the camera back on its start pose.
class _HomeRequests extends ChangeNotifier {
  void request() => notifyListeners();
}
