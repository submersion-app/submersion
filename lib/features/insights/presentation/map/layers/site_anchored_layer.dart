import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/arrow_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/ring_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the layers drawn around a site put in its mark, inside to outside.
const List<SiteAnchoredSource> kSiteAnchoredSources = [
  SeasonsSource(),
  BuddiesSource(),
  ArrowSource(ArrowLayerKind.current),
  ArrowSource(ArrowLayerKind.wind),
];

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
  MarkerClusterLayerOptions? _options;

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final withBubbles = enabled.contains(kSitesLayerId);
    // While the Sites layer is on, what it builds its bubbles from, so the
    // bands sit round the radius each bubble really has. With it off, there
    // is no bubble to clear.
    final paint = withBubbles ? ref.watch(siteMapPaintProvider).value : null;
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
    final closest = camera.zoom >= siteClosestZoom(on);
    if (closest != _closest || _options == null) {
      _closest = closest;
      _options = _buildOptions(
        sites,
        paint,
        on,
        l10n,
        centreDot: !withBubbles,
        closest: closest,
      );
    }
    return WorldWrappedMarkerClusterLayer(options: _options!);
  }

  Marker _marker(
    SiteMapAggregate site,
    SiteBands bands,
    Set<String> on, {
    required bool centreDot,
  }) => Marker(
    key: ValueKey(site.siteId),
    point: LatLng(site.latitude, site.longitude),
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
      maxClusterRadius: siteClusterRadius(on),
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
      onClusterTap: (node) => InsightsMapFrame.maybeOf(
        context,
      )?.zoomToBounds(node.bounds, maxZoom: siteClosestZoom(on)),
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

/// What of a mark takes a tap.
enum SiteMarkTap {
  /// Its ink; anywhere else the tap reaches what is under the mark.
  ink,

  /// Its whole box: on its ink it opens a card, and off it does what a tap
  /// on the map does. A merged mark at the closest zoom, whose box would
  /// otherwise be the cluster plugin's own target.
  box,

  /// Its whole box, by the cluster plugin's own target, which zooms to the
  /// sites.
  plugin,
}

/// The bands around one site, or around the merged mark of several.
class SiteAnchoredMark extends ConsumerWidget {
  const SiteAnchoredMark({
    super.key,
    required this.siteIds,
    required this.place,
    required this.bands,
    required this.on,
    required this.centreDot,
    required this.rotation,
    required this.tap,
  });

  final List<String> siteIds;

  /// The site's name, or how many sites this stands for.
  final String place;
  final SiteBands bands;

  /// The layers drawn around a site that are on.
  final Set<String> on;

  /// Whether a dot marks the centre, with no bubble there to do so.
  final bool centreDot;
  final ValueListenable<double> rotation;
  final SiteMarkTap tap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parts = <SiteMarkPart>[];
    final titles = <(String layerId, String title)>[];
    final l10n = context.l10n;
    Color? innermost;
    for (final source in kSiteAnchoredSources) {
      if (!on.contains(source.layerId)) continue;
      final part = source.watchPart(ref, siteIds, bands);
      if (part == null) continue;
      innermost ??= source.hue;
      parts.add(part);
      titles.add((source.layerId, source.title(l10n)));
    }
    final merged = siteIds.length > 1;
    final fingerprint = mapGroupFingerprint(siteIds);
    // Only whether this mark's own card is open, so a tap rebuilds the
    // marks it touches and no others.
    final selected = ref.watch(
      selectedMapItemProvider.select((s) {
        if (s == null || !on.contains(s.layerId)) return null;
        final mine = merged
            ? s.isGroupOf(s.layerId, siteIds.length, fingerprint)
            : !s.isGroup && s.key == siteIds.single;
        return mine ? s.layerId : null;
      }),
    );
    // Nothing recorded here by any of the layers that are on.
    if (parts.isEmpty) return const SizedBox.shrink();
    if (centreDot) {
      parts.insert(
        0,
        CentreDotPart(layerId: parts.first.layerId, color: innermost!),
      );
    }

    void open(String layerId) => merged
        ? toggleMapGroupSelection(ref, layerId, siteIds)
        : toggleMapSelection(ref, layerId, siteIds.single);

    final painter = SiteMarkPainter(
      parts: parts,
      extent: bands.extent,
      rotation: rotation,
      selectedLayerId: selected,
      selectedColor: Theme.of(context).colorScheme.primary,
    );
    return Semantics(
      button: true,
      selected: selected != null,
      label: l10n.insights_map_semantics_mark(
        mapListJoin(l10n, [for (final (_, title) in titles) title]),
        place,
      ),
      onTap: tap == SiteMarkTap.plugin ? null : () => open(parts.first.layerId),
      // A sighted diver taps the ring or the arrow they mean. A screen
      // reader has one mark for them all, so it offers each by name.
      customSemanticsActions: tap == SiteMarkTap.plugin || titles.length < 2
          ? null
          : {
              for (final (layerId, title) in titles)
                CustomSemanticsAction(label: title): () => open(layerId),
            },
      excludeSemantics: true,
      child: tap == SiteMarkTap.plugin
          ? CustomPaint(painter: painter, size: Size.infinite)
          : _PressedTap(
              behavior: tap == SiteMarkTap.box
                  ? HitTestBehavior.opaque
                  : HitTestBehavior.deferToChild,
              onTap: (pressed) {
                final hit = painter.partAt(pressed);
                if (hit != null) {
                  open(hit.layerId);
                } else {
                  ref.read(selectedMapItemProvider.notifier).state = null;
                }
              },
              child: CustomPaint(painter: painter, size: Size.infinite),
            ),
    );
  }
}

/// Reports a tap by where it was pressed, not by where the finger lifted: a
/// tap may drift further than a ring is thick, and it was the ink under the
/// press that took it.
class _PressedTap extends StatefulWidget {
  const _PressedTap({
    required this.behavior,
    required this.onTap,
    required this.child,
  });

  final HitTestBehavior behavior;
  final void Function(Offset pressed) onTap;
  final Widget child;

  @override
  State<_PressedTap> createState() => _PressedTapState();
}

class _PressedTapState extends State<_PressedTap> {
  /// Held here, not in the builder: the mark can rebuild between the press
  /// and the lift.
  Offset? _pressed;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: widget.behavior,
    onTapDown: (details) => _pressed = details.localPosition,
    onTap: () {
      final pressed = _pressed;
      if (pressed != null) widget.onTap(pressed);
    },
    child: widget.child,
  );
}

/// Paints a mark's [parts] about the middle of its box, and is hit only
/// where one of them has ink.
class SiteMarkPainter extends CustomPainter {
  SiteMarkPainter({
    required this.parts,
    required this.extent,
    required this.rotation,
    this.selectedLayerId,
    required this.selectedColor,
  }) : super(repaint: rotation);

  /// Inside to outside.
  final List<SiteMarkPart> parts;

  /// The side of the mark's box. Held rather than taken from the last
  /// paint: a painter swapped in for an equal one is never painted.
  final double extent;

  /// The map's rotation, in radians clockwise.
  final ValueListenable<double> rotation;

  /// The layer whose card is open for this mark.
  final String? selectedLayerId;
  final Color selectedColor;

  Offset get _centre => Offset(extent / 2, extent / 2);

  /// The part under [position]; the outermost of two, which is the one
  /// drawn on top.
  SiteMarkPart? partAt(Offset position) {
    final fromCentre = position - _centre;
    return parts.reversed
        .where((part) => part.hits(fromCentre, rotation.value))
        .firstOrNull;
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final part in parts) {
      part.paint(
        canvas,
        _centre,
        rotation.value,
        part.layerId == selectedLayerId ? selectedColor : null,
      );
    }
  }

  @override
  bool? hitTest(Offset position) => partAt(position) != null;

  @override
  bool shouldRepaint(SiteMarkPainter oldDelegate) =>
      !listEquals(oldDelegate.parts, parts) ||
      oldDelegate.extent != extent ||
      oldDelegate.rotation != rotation ||
      oldDelegate.selectedLayerId != selectedLayerId ||
      oldDelegate.selectedColor != selectedColor;
}
