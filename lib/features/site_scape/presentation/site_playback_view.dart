import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

/// One dive or underwater route played back at its site: [SiteTerrainPane]
/// with the path on top, where the site has terrain to show it over, else
/// the page's own [standalone] view, which needs no site terrain.
///
/// A site in a lake of the lake pack (issue #5327) goes to the pane
/// directly: the pane draws it with the lake renderer, whatever the seascape
/// has, and waiting for a seascape that is then thrown away would only slow
/// it down. Shared by the dive's and the route's page, so the two decide
/// alike.
class SitePlaybackView extends ConsumerStatefulWidget {
  const SitePlaybackView({
    super.key,
    required this.siteId,
    required this.title,
    required this.playbackContext,
    required this.standalone,
  });

  final String siteId;
  final String title;
  final SeascapePlaybackContext playbackContext;
  final WidgetBuilder standalone;

  @override
  ConsumerState<SitePlaybackView> createState() => _SitePlaybackViewState();
}

class _SitePlaybackViewState extends ConsumerState<SitePlaybackView> {
  /// The site and lake (with its revision) whose lake terrain could not be
  /// read on this page.
  String? _failedLake;

  Widget _page(Widget body) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: body,
  );

  @override
  Widget build(BuildContext context) {
    final siteId = widget.siteId;
    // A device that cannot draw the lake keeps the rule below: the pane
    // would fall back to a seascape that may have no data for the site.
    LakeWater? lake;
    if (ref.watch(lakeMapOfferedProvider) &&
        !ref.watch(lakeRendererUnsupportedProvider)) {
      final lakeAsync = ref.watch(siteLakeProvider(siteId));
      if (!lakeAsync.hasSettled) {
        return _page(const Center(child: CircularProgressIndicator()));
      }
      // Not valueOrNull, which drops the known lake while it is looked up
      // again: the pane would be torn down in the middle of a playback.
      lake = lakeAsync.value;
    }
    final lakeKey = lake == null
        ? null
        : '$siteId|${lake.id}|${lake.asset.sha256}';
    final pane = _page(
      SiteTerrainPane(
        siteId: siteId,
        playbackContext: widget.playbackContext,
        onLakeFailed: lakeKey == null
            ? null
            : (failed) {
                if (mounted && (_failedLake == lakeKey) != failed) {
                  setState(() => _failedLake = failed ? lakeKey : null);
                }
              },
      ),
    );
    if (lakeKey != null && _failedLake != lakeKey) return pane;
    // A site that cannot render terrain (no coordinates, or no bathymetry
    // reachable) would leave SiteTerrainPane showing only a message, with
    // no path or timeline at all; the standalone view still shows the path
    // there, over terrain centered on its own fix or a synthesized seafloor.
    // isolatePaths matches the key SiteTerrainPane itself uses for a
    // playback context, so this pre-check and the pane's own watch share one
    // cache entry instead of the pre-check forcing a second, full-site
    // reconstruction (issue #3571).
    final sceneAsync = ref.watch(
      siteSeascapeProvider((siteId: siteId, isolatePaths: true)),
    );
    if (!sceneAsync.hasSettled) {
      // A lake whose terrain cannot be read keeps its own message and retry
      // while the seascape that may stand in for it loads.
      return lakeKey != null
          ? pane
          : _page(const Center(child: CircularProgressIndicator()));
    }
    // The scene on screen stays while a new one is built (see above).
    return sceneAsync.value is SiteSeascapeReady
        ? pane
        : widget.standalone(context);
  }
}
