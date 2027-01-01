import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_glyph.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Landmarks layer's id in the catalogue.
const String kLandmarksLayerId = 'landmarks';

/// The marker a landmark is drawn in, as on the site's own map.
const double _markerSize = 40;

/// The closest zoom assumed for a map that sets none.
const double _fallbackClosestZoom = 18;

/// How far a site's own mark reaches from the site's position: half the
/// box of the smallest site bubble. A landmark marked on its site's spot
/// is set this clear of it, so the site under it can still be tapped.
final double _siteReach = SiteBubble.extentFor(kSiteBubbleMinRadius) / 2;

/// The features the diver marked on their sites, drawn when the map is
/// zoomed in far enough to tell them apart (issue #6306): the wreck, the
/// mooring, the hazard, with the glyphs the site's own map uses.
///
/// An entry or exit landmark is a place the diver marked on the site. The
/// Entry and exit points layer shows where single dives really went in and
/// came out. They are different things and both may be on.
class LandmarksLayer extends InsightsMapLayer {
  const LandmarksLayer();

  @override
  String get id => kLandmarksLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.places;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 37;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_landmarks;

  @override
  Widget buildMapLayer(BuildContext context) => const _LandmarksMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const _LandmarksOptions();

  @override
  Widget buildLegend(BuildContext context) => const _LandmarksLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _LandmarkCard(landmarkId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapLandmarksProvider),
    (held) => held.landmarks.map((f) => f.position),
  );
}

/// A landmark's name for a reader: its own, or its type's when it has none.
String _landmarkTitle(AppLocalizations l10n, MapLandmark landmark) =>
    landmark.name.trim().isNotEmpty
    ? landmark.name
    : siteFeatureTypeLabel(l10n, landmark.typeName);

/// While the map is zoomed out too far to draw landmarks, how many there
/// are to see: said under the layer's switch as well as in the legend,
/// which a phone starts closed, so the layer never just looks empty.
class _LandmarksOptions extends ConsumerWidget {
  const _LandmarksOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mapLandmarksZoomedInProvider)) return const SizedBox.shrink();
    final count = ref.watch(mapLandmarksProvider).value?.landmarks.length ?? 0;
    if (count == 0) return const SizedBox.shrink();
    return mapOptionNotes(
      context,
      key: const ValueKey('insights_map_landmarksNotes'),
      notes: [context.l10n.insights_map_legend_landmarksZoom(count)],
    );
  }
}

class _LandmarksMapLayer extends ConsumerStatefulWidget {
  const _LandmarksMapLayer();

  @override
  ConsumerState<_LandmarksMapLayer> createState() => _LandmarksMapLayerState();
}

class _LandmarksMapLayerState extends ConsumerState<_LandmarksMapLayer> {
  /// What the legend was last told.
  bool? _reported;

  /// Which landmarks' marks would overlap at the map's closest zoom,
  /// worked out once per load and closest zoom.
  List<MapLandmark>? _slotsOf;
  double? _slotsAtZoom;
  Map<String, LandmarkSlot> _slots = const {};

  /// Where a landmark's marker sits relative to its point: on it, or, in a
  /// group, in its place on the ring around the group's point. Two sit
  /// left and right, and one alone beside its site sits to the left.
  Alignment _placeOf(MapLandmark landmark) {
    final place = _slots[landmark.id];
    if (place == null) return Alignment.center;
    final radius = place.radius;
    final angle = math.pi + 2 * math.pi * place.slot / place.of;
    // flutter_map moves a marker by half its size times its alignment.
    return Alignment(
      radius * math.cos(angle) / (_markerSize / 2),
      radius * math.sin(angle) / (_markerSize / 2),
    );
  }

  /// The point a landmark's marker is tied to: its own position, or its
  /// group's point (its site's position, or the group's middle).
  LatLng _pointOf(MapLandmark landmark) =>
      _slots[landmark.id]?.anchor ?? landmark.position;

  /// Tells the legend whether landmarks are being drawn, after this frame:
  /// a provider cannot be written while the tree is building. Zooming out
  /// past the line takes every landmark off the map, so it also closes a
  /// landmark's card: a card for a mark that is no longer there cannot be
  /// tapped shut.
  void _report(bool zoomedIn) {
    if (_reported == zoomedIn) return;
    _reported = zoomedIn;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(mapLandmarksZoomedInProvider.notifier).state = zoomedIn;
      if (zoomedIn) return;
      final selection = ref.read(selectedMapItemProvider.notifier);
      if (selection.state?.layerId == kLandmarksLayerId) selection.state = null;
    });
  }

  /// Whether [point] is in [camera]'s view, measuring longitude the short
  /// way round from the view's centre. The map repeats the world, so a view
  /// centred just west of the date line shows features just east of it,
  /// and the camera's own bounds stop at the line: a range test on them
  /// would drop those features.
  static bool _inView(MapCamera camera, LatLng point) {
    final bounds = camera.visibleBounds;
    if (point.latitude < bounds.south || point.latitude > bounds.north) {
      return false;
    }
    final worldWidth = camera.getWorldWidthAtZoom();
    if (worldWidth <= 0) return true;
    // Half the view's diagonal, so a rotated map is covered too.
    final reach = camera.size.longestSide * math.sqrt2 / 2;
    final halfWidth = reach / worldWidth * 360;
    if (halfWidth >= 180) return true;
    return longitudeDelta(camera.center.longitude, point.longitude).abs() <=
        halfWidth;
  }

  @override
  Widget build(BuildContext context) {
    final landmarks = ref.watch(mapLandmarksProvider).value?.landmarks;
    final camera = MapCamera.of(context);
    final zoomedIn = camera.zoom >= kLandmarkMinZoom;
    _report(zoomedIn);
    if (!zoomedIn || landmarks == null || landmarks.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    // Overlap is judged where zooming can do no more to part two marks.
    final closestZoom = camera.maxZoom ?? _fallbackClosestZoom;
    if (!identical(landmarks, _slotsOf) || closestZoom != _slotsAtZoom) {
      _slotsOf = landmarks;
      _slotsAtZoom = closestZoom;
      _slots = landmarkSlots(
        landmarks,
        closestZoom: closestZoom,
        footprint: _markerSize,
        siteReach: _siteReach,
      );
    }
    // Only what the view holds: a library can carry thousands of features,
    // and at this zoom the view holds one site's.
    return MarkerLayer(
      key: const ValueKey('landmark_marks'),
      markers: [
        for (final landmark in landmarks)
          if (_inView(camera, _pointOf(landmark)))
            Marker(
              point: _pointOf(landmark),
              width: _markerSize,
              height: _markerSize,
              alignment: _placeOf(landmark),
              child: _LandmarkMark(
                key: ValueKey('landmark_mark_${landmark.id}'),
                landmark: landmark,
                semanticsLabel: l10n.insights_map_semantics_mark(
                  l10n.insights_map_layer_landmarks,
                  _landmarkTitle(l10n, landmark),
                ),
              ),
            ),
      ],
    );
  }
}

/// One feature's glyph, turned to its bearing as the site's own map turns
/// it, with a ring when it is the selected one.
class _LandmarkMark extends ConsumerWidget {
  const _LandmarkMark({
    super.key,
    required this.landmark,
    required this.semanticsLabel,
  });

  final MapLandmark landmark;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      isMapItemSelected(kLandmarksLayerId, landmark.id),
    );
    void onTap() => toggleMapSelection(ref, kLandmarksLayerId, landmark.id);
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: selected
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  )
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s4),
            child: Transform.rotate(
              angle: (landmark.bearingDeg ?? 0) * math.pi / 180,
              child: SiteFeatureGlyph(typeName: landmark.typeName, size: 18),
            ),
          ),
        ),
      ),
    );
  }
}

/// A landmark's card. Read-only: a feature is edited on its site's map.
class _LandmarkCard extends ConsumerWidget {
  const _LandmarkCard({required this.landmarkId});

  final String landmarkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapLandmarksProvider);
    final landmark = async.value?.landmarks
        .where((f) => f.id == landmarkId)
        .firstOrNull;
    if (landmark == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final named = landmark.name.trim().isNotEmpty;
    final notes = landmark.notes.trim();
    return MapRecordCard(
      title: _landmarkTitle(l10n, landmark),
      facts: [
        // The title already says the type of a feature with no name.
        if (named) siteFeatureTypeLabel(l10n, landmark.typeName),
        if (landmark.depthMeters case final depth?)
          l10n.insights_map_card_depth(units.formatDepth(depth)),
        if (landmark.bearingDeg case final bearing?)
          l10n.insights_map_card_bearing(formatBearing(bearing)),
        landmark.siteName,
      ],
      body: notes.isEmpty
          ? null
          : Text(
              notes,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${landmark.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
      ],
    );
  }
}

class _LandmarksLegend extends ConsumerWidget {
  const _LandmarksLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_landmarks;
    final zoomedIn = ref.watch(mapLandmarksZoomedInProvider);
    return MapLegendBlock.async<MapLandmarks>(
      title: title,
      value: ref.watch(mapLandmarksProvider),
      isEmpty: (held) => held.landmarks.isEmpty && held.noPosition == 0,
      onRetry: () => ref.invalidate(mapLandmarksProvider),
      data: (held) {
        final landmarks = held.landmarks;
        // Said at any zoom: zooming in never brings these into view.
        final unplaced = [
          if (held.noPosition > 0)
            l10n.insights_map_legend_landmarksUnplaced(held.noPosition),
        ];
        if (!zoomedIn) {
          return MapLegendBlock(
            title: title,
            notes: [
              if (landmarks.isNotEmpty)
                l10n.insights_map_legend_landmarksZoom(landmarks.length),
              ...unplaced,
            ],
          );
        }
        // In the order the types first appear, so the legend does not
        // reshuffle as the data reloads.
        final byType = <String, int>{};
        for (final landmark in landmarks) {
          byType[landmark.typeName] = (byType[landmark.typeName] ?? 0) + 1;
        }
        return MapLegendBlock(
          title: title,
          rows: [
            for (final MapEntry(:key, :value) in byType.entries)
              (
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 20,
                    child: SiteFeatureGlyph(typeName: key, size: 12),
                  ),
                ),
                l10n.insights_map_legend_labelCount(
                  siteFeatureTypeLabel(l10n, key),
                  value,
                ),
              ),
          ],
          notes: unplaced,
        );
      },
    );
  }
}
