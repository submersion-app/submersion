import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_legend.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_options.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/maps/domain/map_utils.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Sites layer's id in the catalogue and the on/off state.
const String kSitesLayerId = 'sites';

/// One bubble per site, sized by one choice and colored by another.
class SitesLayer extends InsightsMapLayer {
  const SitesLayer();

  @override
  String get id => kSitesLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => true;

  @override
  int get drawOrder => 30;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_sites;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.choice(
      'sizeBy',
      siteMapSizeByProvider,
      SiteMapSizeBy.values,
      SiteMapSizeBy.dives,
    ),
    MapLayerOption<SiteMapColorBy>(
      key: 'colorBy',
      provider: siteMapColorByProvider,
      initial: const SiteMapColorNone(),
      encode: encodeSiteMapColorBy,
      decode: (json) => json is String ? decodeSiteMapColorBy(json) : null,
    ),
    MapLayerOption.pick('currency', siteMapCurrencyChoiceProvider),
    MapLayerOption.pick('gearItem', siteMapGearItemChoiceProvider),
    MapLayerOption.pick('customField', siteMapCustomFieldKeyChoiceProvider),
    MapLayerOption.pick('compareGroup', siteMapCompareGroupChoiceProvider),
  ];

  @override
  Widget buildMapLayer(BuildContext context) => const _SitesMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const SitesOptions();

  @override
  Widget buildLegend(BuildContext context) => const SitesLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _SiteCardFor(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) =>
      ref.watch(siteMapColorByProvider) is SiteMapColorCompare
      // Both groups' sites, as it draws both.
      ? framePointsOf(
          ref.watch(siteMapSitesProvider),
          (sites) => sites.map((s) => LatLng(s.latitude, s.longitude)),
        )
      : watchSiteFramePoints(ref);
}

/// The positions of the sites in scope: what the Sites, Dive density and
/// Journey lines layers all draw from. Null while they load, and nothing
/// once the load has failed, as [framePointsOf] reads every layer's data.
List<LatLng>? watchSiteFramePoints(WidgetRef ref) => framePointsOf(
  ref.watch(siteMapAggregatesProvider),
  (sites) => sites.map((s) => LatLng(s.latitude, s.longitude)),
);

/// The card of the site [siteId]. It shows the value behind the bubble's
/// color, so it reads the sites with the current choices' extras merged in,
/// falling back to the plain aggregates while those load.
class _SiteCardFor extends ConsumerWidget {
  const _SiteCardFor({required this.siteId});

  final String siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plain = ref.watch(siteMapAggregatesProvider);
    final sites = ref.watch(siteMapSitesProvider).value ?? plain.value;
    final site = sites?.where((s) => s.siteId == siteId).firstOrNull;
    if (site != null) return SiteMapCard(site: site);
    // Gone from loaded data: close the card. While loading, wait.
    if (plain.hasValue && !plain.isLoading) return const ClearMapSelection();
    return const SizedBox.shrink();
  }
}

class _SitesMapLayer extends ConsumerStatefulWidget {
  const _SitesMapLayer();

  @override
  ConsumerState<_SitesMapLayer> createState() => _SitesMapLayerState();
}

class _SitesMapLayerState extends ConsumerState<_SitesMapLayer> {
  /// What the cached [_options] were built from. The cluster plugin rebuilds
  /// its whole tree when it gets a new marker list, so the list is reused
  /// until the data, the paint, the language or the merge distance changes
  /// (the plugin reads the distance only with a new list); a selection change
  /// reaches only the bubbles, which watch it themselves.
  List<SiteMapAggregate>? _sites;
  SiteMapPaint? _paint;
  AppLocalizations? _l10n;
  int? _clusterRadius;

  /// Where the longitudes of [_markers] count from, so that sites merge
  /// across the date line. The layers drawn around a site do the same.
  double _worldCentre = 0;
  bool? _spiderfy;
  List<Marker>? _markers;
  MarkerClusterLayerOptions? _options;

  @override
  Widget build(BuildContext context) {
    final paint = ref.watch(siteMapPaintProvider).value;
    final sites = ref.watch(siteMapSitesProvider).value;
    if (paint == null || sites == null || sites.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final clusterRadius = ref.watch(
      enabledInsightsMapLayersProvider.select(
        (on) => siteClusterRadius(on, largestBubble: paint.largestRadius),
      ),
    );
    final closestZoom = siteClosestZoom(clusterRadius);
    // Below the zoom a tapped cluster frames to, a tap always zooms in, so
    // the plugin must not also fan the cluster's sites out (it would build
    // every one of them, then fold them back as the camera moves). From
    // there in, spreading them in place is the only way to reach them.
    final spiderfy = MapCamera.of(context).zoom >= closestZoom;
    // The plugin re-clusters every marker whenever it gets a new marker
    // list, so the list is rebuilt only for new data, paint, language or
    // merge distance; crossing the spread-in-place zoom swaps the options,
    // not the list.
    if (!identical(sites, _sites) ||
        !identical(paint, _paint) ||
        l10n != _l10n ||
        clusterRadius != _clusterRadius ||
        _markers == null) {
      _sites = sites;
      _paint = paint;
      _l10n = l10n;
      _clusterRadius = clusterRadius;
      _worldCentre = worldCentreFor([for (final s in sites) s.longitude]);
      _markers = _buildMarkers(sites, paint, l10n);
      _options = null;
    }
    if (spiderfy != _spiderfy || _options == null) {
      _spiderfy = spiderfy;
      _options = _buildOptions(
        sites,
        paint,
        l10n,
        _markers!,
        clusterRadius: clusterRadius,
        closestZoom: closestZoom,
        spiderfy: spiderfy,
      );
    }
    return WorldWrappedMarkerClusterLayer(
      options: _options!,
      worldCentre: _worldCentre,
    );
  }

  /// The dives a bubble stands for: of either group, while two are compared.
  static int _dives(SiteMapValues values) =>
      values.compare?.either ?? values.diveCount;

  /// One marker per site, each holding its own selectable bubble.
  List<Marker> _buildMarkers(
    List<SiteMapAggregate> sites,
    SiteMapPaint paint,
    AppLocalizations l10n,
  ) => [
    for (final site in sites)
      Marker(
        key: ValueKey(site.siteId),
        point: aroundWorldCentre(
          LatLng(site.latitude, site.longitude),
          _worldCentre,
        ),
        width: SiteBubble.extentFor(paint.radiusOf(site.values)),
        height: SiteBubble.extentFor(paint.radiusOf(site.values)),
        child: _SelectableSiteBubble(
          siteId: site.siteId,
          radius: paint.radiusOf(site.values),
          color: paint.colorOf(site.values, paint.counts[site.siteId]),
          semanticsLabel: l10n.insights_map_semantics_site(
            site.name,
            l10n.insights_map_card_dives(_dives(site.values)),
          ),
        ),
      ),
  ];

  MarkerClusterLayerOptions _buildOptions(
    List<SiteMapAggregate> sites,
    SiteMapPaint paint,
    AppLocalizations l10n,
    List<Marker> markers, {
    required int clusterRadius,
    required double closestZoom,
    required bool spiderfy,
  }) {
    final byId = {for (final s in sites) s.siteId: s};

    List<SiteMapAggregate> membersOf(List<Marker> markers) => [
      for (final m in markers) ?byId[(m.key! as ValueKey<String>).value],
    ];

    ({SiteMapValues values, Map<String, int> keys}) merged(
      List<SiteMapAggregate> members,
    ) => (
      values: SiteMapValues.combine(members.map((s) => s.values)),
      keys: combineKeyCounts([
        for (final s in members) paint.counts[s.siteId] ?? const {},
      ]),
    );

    return MarkerClusterLayerOptions(
      markers: markers,
      maxClusterRadius: clusterRadius,
      size: Size.square(SiteBubble.extentFor(kSiteBubbleMaxRadius)),
      computeSize: (markers) {
        final m = merged(membersOf(markers));
        return Size.square(
          SiteBubble.extentFor(paint.radiusOfMerged(m.values)),
        );
      },
      markerChildBehavior: true,
      showPolygon: false,
      // The plugin's own zoom frames the cluster with no padding, leaving
      // its outer sites on the map's edges; the page frames it instead,
      // like every other map in the app.
      zoomToBoundsOnClick: false,
      spiderfyCluster: spiderfy,
      onClusterTap: (node) => InsightsMapFrame.maybeOf(context)?.zoomToBounds(
        node.bounds,
        maxZoom: closestZoom,
        worldCentre: _worldCentre,
      ),
      builder: (context, markers) {
        final members = membersOf(markers);
        final m = merged(members);
        final radius = paint.radiusOfMerged(m.values);
        final bubble = SiteBubble(
          radius: radius,
          color: paint.colorOf(m.values, m.keys),
          siteCount: members.length,
          semanticsLabel: l10n.insights_map_semantics_site(
            l10n.insights_map_cluster_sites(members.length),
            l10n.insights_map_card_dives(_dives(m.values)),
          ),
        );
        // Further out a tap anywhere in the box zooms to the sites, as one
        // on the ring does. Here the two differ.
        if (!spiderfy) return bubble;
        return Stack(
          fit: StackFit.expand,
          children: [
            MergedBubbleRingTaps(
              siteIds: [for (final s in members) s.siteId],
              bubbleRadius: radius,
              extent: SiteBubble.extentFor(radius),
            ),
            bubble,
          ],
        );
      },
    );
  }
}

/// One site's bubble, watching only whether its own site is selected, so a
/// tap rebuilds two bubbles rather than the marker list.
class _SelectableSiteBubble extends ConsumerWidget {
  const _SelectableSiteBubble({
    required this.siteId,
    required this.radius,
    required this.color,
    required this.semanticsLabel,
  });

  final String siteId;
  final double radius;
  final Color color;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(isMapItemSelected(kSitesLayerId, siteId));
    return SiteBubble(
      key: ValueKey('site_bubble_$siteId'),
      radius: radius,
      color: color,
      selected: selected,
      semanticsLabel: semanticsLabel,
      onTap: () => toggleMapSelection(ref, kSitesLayerId, siteId),
    );
  }
}
