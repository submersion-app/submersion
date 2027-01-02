import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/maps/domain/map_utils.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The marks of the layers drawn around a site (issue #6412): one marker
/// for every site the Sites layer draws, in its order and with its merge
/// distance, so the two merge the same sites at every zoom and a merged
/// ring is centred on its merged bubble.
///
/// The cluster plugin makes the whole box of a merged mark one tap target,
/// so a cluster layer each would leave only the topmost of the four
/// tappable, besides merging the same sites four times over. So they share
/// one: each of them builds this widget, and only the lowest of those that
/// are on draws.
class SiteAnchoredLayer extends ConsumerWidget {
  const SiteAnchoredLayer({super.key, required this.layerId});

  final String layerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final lowest = kSiteAnchoredLayerIds.where(enabled.contains).firstOrNull;
    return lowest == layerId
        ? const _SiteAnchoredMarks()
        : const SizedBox.shrink();
  }
}

class _SiteAnchoredMarks extends ConsumerStatefulWidget {
  const _SiteAnchoredMarks();

  @override
  ConsumerState<_SiteAnchoredMarks> createState() => _SiteAnchoredMarksState();
}

class _SiteAnchoredMarksState extends ConsumerState<_SiteAnchoredMarks> {
  /// The map's rotation. Painters listen to it, so turning the map repaints
  /// the marks and rebuilds none of them.
  final ValueNotifier<double> _rotation = ValueNotifier(0);

  /// What the cached [_markers] were built from. The cluster plugin merges
  /// every marker again when it gets a new list, so the list is rebuilt
  /// only for new sites, sizes, layers or language, or when other sites
  /// have something drawn. The layers' own data and the selection reach a
  /// mark through what it watches.
  List<SiteMapAggregate>? _sites;
  SiteMapPaint? _paint;
  Set<String>? _on;
  List<Set<String>> _drawn = const [];
  AppLocalizations? _l10n;
  bool? _closest;
  List<Marker>? _markers;

  /// Where the longitudes of [_markers] count from, as in the Sites layer.
  double _worldCentre = 0;
  MarkerClusterLayerOptions? _options;

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final bubblePaint = enabled.contains(kSitesLayerId)
        ? ref.watch(siteMapPaintProvider)
        : null;
    // While the Sites layer is on, what it builds its bubbles from, so the
    // bands sit round the radius each bubble really has. With it off, there
    // is no bubble to clear, and none either once what it sizes or colors
    // them by has failed to load: that is no reason to hide these layers.
    final withBubbles =
        bubblePaint != null && (bubblePaint.hasValue || !bubblePaint.hasError);
    final paint = withBubbles ? bubblePaint.value : null;
    final sites = withBubbles
        ? ref.watch(siteMapSitesProvider).value
        : ref.watch(siteMapAggregatesProvider).value;
    if (sites == null || sites.isEmpty || (withBubbles && paint == null)) {
      return const SizedBox.shrink();
    }
    final camera = MapCamera.of(context);
    _rotation.value = camera.rotationRad;
    final l10n = context.l10n;
    final on = {
      for (final id in kSiteAnchoredLayerIds)
        if (enabled.contains(id)) id,
    };
    final drawn = [
      for (final source in kSiteAnchoredSources)
        if (on.contains(source.layerId)) ref.watch(source.drawn),
    ];
    final sameDrawn =
        drawn.length == _drawn.length &&
        drawn.indexed.every((d) => setEquals(d.$2, _drawn[d.$1]));
    // Kept whether or not they differ: equal sets that are the same object
    // compare at once, on every frame of a pan.
    _drawn = drawn;
    final clusterRadius = siteClusterRadius(
      on,
      largestBubble: paint?.largestRadius,
    );
    if (!sameDrawn ||
        !identical(sites, _sites) ||
        !identical(paint, _paint) ||
        !setEquals(on, _on) ||
        l10n != _l10n ||
        _markers == null) {
      _sites = sites;
      _paint = paint;
      _on = on;
      _l10n = l10n;
      _worldCentre = worldCentreFor([for (final s in sites) s.longitude]);
      _markers = [
        for (final site in sites)
          _marker(
            site,
            siteBands(
              bubbleRadius:
                  paint?.radiusOf(site.values) ?? kSiteBubbleMinRadius,
              on: on,
            ),
            on,
            centreDot: !withBubbles,
          ),
      ];
      _options = null;
    }
    // From the zoom a tapped merged mark frames to, zooming can no longer
    // part its sites, so its tap opens a card for them together instead.
    final closest = camera.zoom >= siteClosestZoom(clusterRadius);
    if (closest != _closest || _options == null) {
      _closest = closest;
      _options = _buildOptions(
        sites,
        paint,
        on,
        l10n,
        centreDot: !withBubbles,
        closest: closest,
        clusterRadius: clusterRadius,
      );
    }
    return WorldWrappedMarkerClusterLayer(
      options: _options!,
      worldCentre: _worldCentre,
    );
  }

  Marker _marker(
    SiteMapAggregate site,
    SiteBands bands,
    Set<String> on, {
    required bool centreDot,
  }) => Marker(
    key: ValueKey(site.siteId),
    point: aroundWorldCentre(
      LatLng(site.latitude, site.longitude),
      _worldCentre,
    ),
    width: bands.extent,
    height: bands.extent,
    child: SiteAnchoredMark(
      siteIds: [site.siteId],
      place: site.name,
      bands: bands,
      on: on,
      centreDot: centreDot,
      rotation: _rotation,
      tap: SiteMarkTap.ink,
    ),
  );

  MarkerClusterLayerOptions _buildOptions(
    List<SiteMapAggregate> sites,
    SiteMapPaint? paint,
    Set<String> on,
    AppLocalizations l10n, {
    required bool centreDot,
    required bool closest,
    required int clusterRadius,
  }) {
    final byId = {for (final s in sites) s.siteId: s};

    List<String> idsOf(List<Marker> markers) => [
      for (final m in markers) (m.key! as ValueKey<String>).value,
    ];

    SiteBands bandsOf(List<String> ids) => siteBands(
      bubbleRadius:
          paint?.radiusOfMerged(
            SiteMapValues.combine([for (final id in ids) ?byId[id]?.values]),
          ) ??
          kSiteBubbleMinRadius,
      on: on,
    );

    final drawn = _drawn;
    bool draws(List<String> ids) =>
        ids.any((id) => drawn.any((sites) => sites.contains(id)));

    // The plugin asks for every merged mark on every frame, and holds one
    // marker list per merged mark for as long as it stands. Handing back the
    // same widget for the same list spares a pan rebuilding them all; what
    // can change meanwhile, a mark watches itself. Held weakly: each copy of
    // the world that scrolls into view has lists of its own.
    final marks = Expando<Widget>();

    return MarkerClusterLayerOptions(
      markers: _markers!,
      maxClusterRadius: clusterRadius,
      size: Size.square(
        siteBands(bubbleRadius: kSiteBubbleMaxRadius, on: on).extent,
      ),
      // The plugin makes a merged mark's whole box a tap target, one with
      // nothing drawn included (sites a picked buddy never dived, or whose
      // data is loading). With no size it covers nothing: not the map, and
      // not a ring or an arrow beside it.
      computeSize: (markers) {
        final ids = idsOf(markers);
        return draws(ids) ? Size.square(bandsOf(ids).extent) : Size.zero;
      },
      markerChildBehavior: true,
      showPolygon: false,
      zoomToBoundsOnClick: false,
      // Never spread in place: a ring away from its bubble says nothing.
      spiderfyCluster: false,
      onClusterTap: (node) => InsightsMapFrame.maybeOf(context)?.zoomToBounds(
        node.bounds,
        maxZoom: siteClosestZoom(clusterRadius),
        worldCentre: _worldCentre,
      ),
      builder: (context, markers) => marks[markers] ??= () {
        final ids = idsOf(markers);
        return SiteAnchoredMark(
          siteIds: ids,
          place: l10n.insights_map_cluster_sites(ids.length),
          bands: bandsOf(ids),
          on: on,
          centreDot: centreDot,
          rotation: _rotation,
          tap: closest ? SiteMarkTap.box : SiteMarkTap.plugin,
        );
      }(),
    );
  }
}
