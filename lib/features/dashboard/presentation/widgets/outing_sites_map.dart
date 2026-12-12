import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';

/// Where an outing map's camera stands.
typedef OutingMapCamera = ({LatLng center, double zoom});

/// A still map of an outing's dive sites, a pin for each, for the cover of
/// an outing card with no photo. Built like the dive details header's map:
/// the app's tile layer, the diver pin, no interaction, a camera that never
/// moves after it is placed.
///
/// Only its tile credits take pointers. Everywhere else the map is a
/// picture, as under an `IgnorePointer`: a tap, a long press or a swipe
/// belongs to the card and the lists around it, which flutter_map's own
/// recognizers would otherwise win.
class OutingSitesMap extends StatefulWidget {
  /// At least one site.
  final List<OutingSite> sites;

  /// Drawn over the tiles and pins but under the tile credits, taking no
  /// pointers: a card's fade, which must not hide the credits.
  final Widget? overlay;

  const OutingSitesMap({required this.sites, this.overlay, super.key});

  /// The zoom for a single site, the dive details header's.
  static const double singleSiteZoom = 12;

  /// Room around the pins: the sides, the top, and the fade into the card's
  /// text strip at the bottom. Off the spacing scale because it is the
  /// card's fade, not a gap between widgets.
  @visibleForTesting
  static const EdgeInsets sitesPadding = EdgeInsets.fromLTRB(36, 30, 36, 52);

  /// How far, in zoom levels, the framing for a new size may drift from the
  /// camera in place before the map is framed again.
  static const double _refitZoomStep = 0.25;

  static const Crs _crs = Epsg3857();

  /// [sitesPadding], shrunk so it takes at most half of [size] on each
  /// axis: a small map still frames its sites rather than the world.
  static EdgeInsets _paddingFor(Size size) {
    const p = sitesPadding;
    final across = math.min(1.0, size.width / 2 / p.horizontal);
    final down = math.min(1.0, size.height / 2 / p.vertical);
    return EdgeInsets.fromLTRB(
      p.left * across,
      p.top * down,
      p.right * across,
      p.bottom * down,
    );
  }

  /// The camera that shows every one of [points] (at least one) in a map
  /// of [size]: the single-site view for one site, or for a size with
  /// nothing to frame in, otherwise all of them framed inside
  /// [sitesPadding] (shrunk to half of each axis on a small map), no closer
  /// than a single site shows and no wider than zoom 0. Sites either side
  /// of the 180th meridian are framed across it, not across the world.
  ///
  /// Worked out before the map is built, so the map starts on it and never
  /// moves. `MapOptions.initialCameraFit` would move the camera after the
  /// first frame instead, and this map shows its tiles at once: a tile that
  /// comes straight from the image cache (a postcard swiped away and back)
  /// makes flutter_map prune against the camera of the layer's last build,
  /// which discards the tiles of the framed view it just loaded. A map that
  /// never moves never asks for them again (issue #5442; the same race as
  /// the dive details header's map, issue #3285).
  @visibleForTesting
  static OutingMapCamera cameraFor(List<LatLng> points, Size size) {
    assert(points.isNotEmpty, 'An outing map shows at least one site');
    final single = (center: points.first, zoom: singleSiteZoom);
    if (points.length < 2 || size.isEmpty || !size.isFinite) return single;

    final world = _crs.scale(0);
    final eastOf = _wrapCut(points);
    final projected = [
      for (final p in points)
        _crs.latLngToOffset(p, 0) +
            Offset(p.longitude <= eastOf ? world : 0, 0),
    ];
    final span = Rect.fromPoints(projected.first, projected.first);
    final bounds = projected.fold(
      span,
      (r, o) => r.expandToInclude(Rect.fromPoints(o, o)),
    );

    final padding = _paddingFor(size);
    final room = padding.deflateSize(size);
    final scale = math.min(
      room.width / bounds.width,
      room.height / bounds.height,
    );
    final zoom = scale.isFinite
        ? (math.log(scale) / math.ln2).clamp(0.0, singleSiteZoom)
        : singleSiteZoom;

    final factor = math.pow(2, zoom).toDouble();
    final offset = Offset(
      (padding.right - padding.left) / 2,
      (padding.bottom - padding.top) / 2,
    );
    final center = bounds.center * factor + offset;
    final worldAtZoom = world * factor;
    final wrapped = Offset(center.dx % worldAtZoom, center.dy);
    return (center: _crs.offsetToLatLng(wrapped, zoom), zoom: zoom);
  }

  /// The longitude at the west side of the widest gap between the sites,
  /// when framing across the 180th meridian is narrower than framing
  /// across the world; sites at or west of it are moved a world east.
  /// Negative infinity when no site needs moving.
  static double _wrapCut(List<LatLng> points) {
    final longitudes = [for (final p in points) p.longitude]..sort();
    var widest = longitudes.first + 360 - longitudes.last;
    var cut = double.negativeInfinity;
    for (var i = 0; i + 1 < longitudes.length; i++) {
      final gap = longitudes[i + 1] - longitudes[i];
      if (gap > widest) {
        widest = gap;
        cut = longitudes[i];
      }
    }
    return cut;
  }

  /// Whether [placed] still frames [points] in a map of [size]: it is the
  /// framing [size] gets, or every pin is at least half the padding inside
  /// the edges and the zoom is no more than a small step from that framing.
  /// The first case covers sites the map cannot frame even at zoom 0, whose
  /// pins stay outside the margin of every camera.
  @visibleForTesting
  static bool stillFrames(
    List<LatLng> points,
    OutingMapCamera placed,
    Size size,
  ) {
    final fitted = cameraFor(points, size);
    if (fitted == placed) return true;
    if ((fitted.zoom - placed.zoom).abs() > _refitZoomStep) return false;
    if (points.length < 2) return fitted.center == placed.center;
    final camera = MapCamera.initialCamera(
      MapOptions(initialCenter: placed.center, initialZoom: placed.zoom),
    ).withNonRotatedSize(size);
    final margin = _paddingFor(size) / 2;
    final inside = margin.deflateRect(Offset.zero & size);
    final world = camera.getWorldWidthAtZoom();
    for (final p in points) {
      final o = camera.latLngToScreenOffset(p);
      // The world copy nearest the middle, as the marker layer draws it.
      final x = o.dx - world * ((o.dx - size.width / 2) / world).round();
      if (!_within(inside, Offset(x, o.dy))) return false;
    }
    return true;
  }

  /// Whether [o] lies in [r], allowing half a pixel of rounding.
  static bool _within(Rect r, Offset o) =>
      o.dx >= r.left - 0.5 &&
      o.dx <= r.right + 0.5 &&
      o.dy >= r.top - 0.5 &&
      o.dy <= r.bottom + 0.5;

  @override
  State<OutingSitesMap> createState() => _OutingSitesMapState();
}

class _OutingSitesMapState extends State<OutingSitesMap> {
  /// The camera of the map in place, and how many maps have been placed:
  /// the key that remounts the map when it has to be framed again.
  OutingMapCamera? _placed;
  int _generation = 0;

  /// Given to flutter_map so the map is no stop in the Tab order: with the
  /// keys off it has nothing to show or do there. Its credits button keeps
  /// its own focus.
  final FocusNode _focus = FocusNode(
    debugLabel: 'OutingSitesMap',
    skipTraversal: true,
    canRequestFocus: false,
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(OutingSitesMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameSites(oldWidget.sites, widget.sites)) _placed = null;
  }

  static bool _sameSites(List<OutingSite> a, List<OutingSite> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The camera for a map of [size]: the one in place while it still frames
  /// the sites, otherwise a new framing on a new map. A map is never moved:
  /// a new one starts on its camera, so its tiles are never pruned against
  /// an old one (see [OutingSitesMap.cameraFor]).
  OutingMapCamera _cameraFor(List<LatLng> points, Size size) {
    final placed = _placed;
    if (placed != null && OutingSitesMap.stillFrames(points, placed, size)) {
      return placed;
    }
    _generation++;
    return _placed = OutingSitesMap.cameraFor(points, size);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final points = [
      for (final s in widget.sites) LatLng(s.latitude, s.longitude),
    ];
    if (points.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        // No size yet: nothing to frame and nothing to show. The map is
        // built once there is one, already framed.
        if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();
        final camera = _cameraFor(points, size);
        return _CreditsOnlyHitTest(
          child: FlutterMap(
            key: ValueKey(_generation),
            options: MapOptions(
              initialCenter: camera.center,
              initialZoom: camera.zoom,
              backgroundColor: scheme.primaryContainer,
              interactionOptions: InteractionOptions(
                flags: InteractiveFlag.none,
                // flutter_map's defaults take focus and pan with the arrow
                // keys whatever the flags say, which would move the camera.
                keyboardOptions: KeyboardOptions(
                  enableArrowKeysPanning: false,
                  autofocus: false,
                  focusNode: _focus,
                ),
                // So does a click or drag with a Control key held: it turns
                // the map.
                cursorKeyboardRotationOptions:
                    CursorKeyboardRotationOptions.disabled(),
              ),
            ),
            children: [
              // The camera never moves (see [OutingSitesMap.cameraFor]),
              // so tiles may show at once, and a postcard swiped back shows
              // its map without a blink.
              const SubmersionMapLayers(
                overlays: MapOverlayScope.none,
                tileDisplay: TileDisplay.instantaneous(),
              ),
              MarkerLayer(
                markers: [
                  for (final p in points)
                    Marker(
                      point: p,
                      width: 22,
                      height: 22,
                      child: _SitePin(
                        color: scheme.primary,
                        ring: scheme.onPrimary,
                      ),
                    ),
                ],
              ),
              if (widget.overlay case final overlay?)
                Positioned.fill(child: IgnorePointer(child: overlay)),
              // Each tile source requires visible credit, folded here into
              // an info button that has to stay tappable, so it comes last
              // and nothing is drawn over it.
              const _Credits(
                child: MapAttribution(overlays: MapOverlayScope.none),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Lets pointers into its map only where they land on the map's [_Credits];
/// elsewhere it is not hit at all, like an `IgnorePointer`. flutter_map
/// registers tap, long-press and scale recognizers whatever its flags say,
/// and over the card they would win the tap from the card's ink and the
/// swipe from the lists after a press held for half a second.
class _CreditsOnlyHitTest extends SingleChildRenderObjectWidget {
  const _CreditsOnlyHitTest({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCreditsOnlyHitTest();
}

class _RenderCreditsOnlyHitTest extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // A trial run first: hit testing has no side effects, and the real run
    // must not hold the map's entries unless the credits are hit.
    final trial = BoxHitTestResult();
    if (!super.hitTest(trial, position: position)) return false;
    if (!trial.path.any((e) => e.target is _RenderCredits)) return false;
    return super.hitTest(result, position: position);
  }
}

/// Marks the map's credits for [_CreditsOnlyHitTest]. It is hit only where
/// its child is: the info button, or the credits once they are open.
class _Credits extends SingleChildRenderObjectWidget {
  const _Credits({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCredits();
}

class _RenderCredits extends RenderProxyBox {}

/// The diver pin the app's site maps use, a little smaller for a card.
class _SitePin extends StatelessWidget {
  final Color color;
  final Color ring;

  const _SitePin({required this.color, required this.ring});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: ring, width: 2),
    ),
    child: Center(child: Icon(Icons.scuba_diving, size: 11, color: ring)),
  );
}
