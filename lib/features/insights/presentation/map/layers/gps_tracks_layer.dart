import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gps_log/presentation/widgets/track_row_labels.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The GPS tracks layer's id in the catalogue.
const String kGpsTracksLayerId = 'gpsTracks';

/// A track line's width, and the glyph at its start.
const double kMapTrackLineWidth = 3;
const double kMapTrackGlyphSize = 22;
const IconData _glyph = Icons.directions_boat_outlined;

/// How close a track's start is to a site, in degrees (about 28 m), for the
/// two to overlap even at the closest zoom: the largest bubble and the
/// glyph together reach about that far there.
const double _onSiteDegrees = 0.00025;

/// Whether [start] sits on one of [sites]: zooming in would never pull
/// the track's glyph clear of that site's bubble.
bool _startsOnSite(LatLng start, List<SiteMapAggregate> sites) {
  final across = math.cos(start.latitudeInRad);
  return sites.any(
    (s) =>
        (s.latitude - start.latitude).abs() < _onSiteDegrees &&
        (s.longitude - start.longitude).abs() * across < _onSiteDegrees,
  );
}

/// A track's title: the diver's label, else when it started, as the Tracks
/// list titles it.
String mapTrackTitle(UnitFormatter units, String? name, DateTime start) =>
    name ?? '${units.formatDate(start)} ${units.formatTime(start)}';

/// Surface GPS tracks as lines, each with a glyph at its start that takes
/// the tap and stays findable when the line is a few pixels long (issue
/// #6086).
class GpsTracksLayer extends InsightsMapLayer {
  const GpsTracksLayer();

  @override
  String get id => kGpsTracksLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.routesAndTrips;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 24;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_gpsTracks;

  @override
  Widget buildMapLayer(BuildContext context) => const _GpsTracksMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _GpsTracksLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _TrackCard(trackId: key);

  /// The start of each line. A track's position is in its line, so this is
  /// not known until every line has loaded or failed: an empty list in the
  /// meantime would have the page call a map of tracks empty.
  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) {
    final tracks = ref.watch(mapTracksProvider);
    if (!tracks.hasValue) return framePointsOf(tracks, (_) => const []);
    final lines = ref.watch(mapTrackLinesProvider);
    if (ref.watch(mapTrackLinesPendingProvider)) return null;
    return [
      for (final track in tracks.requireValue.tracks) ?lines[track.id]?.first,
    ];
  }
}

class _GpsTracksMapLayer extends ConsumerWidget {
  const _GpsTracksMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(mapTracksProvider).value?.tracks;
    if (tracks == null || tracks.isEmpty) return const SizedBox.shrink();
    final lines = ref.watch(mapTrackLinesProvider);
    final drawn = [
      for (final t in tracks)
        if (lines[t.id] != null) t,
    ];
    if (drawn.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final extent = Size.square(MapMark.extentFor(kMapTrackGlyphSize));
    // A site's bubble is drawn above this layer, and takes the tap, so a
    // track that starts on a site in view has its glyph moved clear of it.
    // Read only while Sites is on: with it off there is no bubble.
    final sitesOn = ref.watch(
      enabledInsightsMapLayersProvider.select((l) => l.contains(kSitesLayerId)),
    );
    final sites = sitesOn
        ? ref.watch(siteMapAggregatesProvider).value ??
              const <SiteMapAggregate>[]
        : const <SiteMapAggregate>[];

    return Stack(
      children: [
        PolylineLayer(
          key: MapTrackStyle.underlayKey,
          polylines: MapTrackStyle.underlay([
            for (final t in drawn) lines[t.id]!,
          ], strokeWidth: kMapTrackLineWidth),
        ),
        PolylineLayer(
          key: const ValueKey('gps_track_lines'),
          polylines: [
            for (final t in drawn)
              MapTrackStyle.line(
                points: lines[t.id]!,
                strokeWidth: kMapTrackLineWidth,
                color: MapDataColors.gpsTrack,
              ),
          ],
        ),
        ClusteredMarksLayer(
          // The glyphs move when a line loads or is trimmed, so the lines
          // are part of what the marks were built from.
          identity: (tracks, lines, l10n, units, sites),
          marks: [
            for (final t in drawn)
              MapMarkSpec(
                key: t.id,
                point: lines[t.id]!.first,
                size: extent,
                placement: _startsOnSite(lines[t.id]!.first, sites)
                    ? MapMarkSlot.tracks
                    : null,
                child: _TrackGlyph(
                  trackId: t.id,
                  semanticsLabel: l10n.insights_map_semantics_mark(
                    l10n.insights_map_layer_gpsTracks,
                    mapTrackTitle(units, t.name, t.start),
                  ),
                ),
              ),
          ],
          clusterSize: extent,
          clusterBuilder: (context, keys) => MapMark(
            shape: MapMarkShape.glyph,
            color: MapDataColors.gpsTrack,
            size: kMapTrackGlyphSize,
            icon: _glyph,
            label: '${keys.length}',
            semanticsLabel: l10n.insights_map_semantics_mark(
              l10n.insights_map_layer_gpsTracks,
              l10n.insights_map_semantics_area(keys.length),
            ),
          ),
        ),
      ],
    );
  }
}

/// One track's glyph, watching only whether it is the selected one.
class _TrackGlyph extends ConsumerWidget {
  const _TrackGlyph({required this.trackId, required this.semanticsLabel});

  final String trackId;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('gps_track_glyph_$trackId'),
    shape: MapMarkShape.glyph,
    color: MapDataColors.gpsTrack,
    size: kMapTrackGlyphSize,
    icon: _glyph,
    selected: ref.watch(isMapItemSelected(kGpsTracksLayerId, trackId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kGpsTracksLayerId, trackId),
  );
}

class _TrackCard extends ConsumerWidget {
  const _TrackCard({required this.trackId});

  final String trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapTracksProvider);
    final track = async.value?.tracks.where((t) => t.id == trackId).firstOrNull;
    if (track == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final started =
        '${units.formatDate(track.start)} '
        '${units.formatTime(track.start)}';
    return MapRecordCard(
      title: mapTrackTitle(units, track.name, track.start),
      facts: [
        // The start is the title when the track has no name.
        if (track.name != null) started,
        formatCompactDuration(track.duration),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push(gpsTrackLocation(track.id)),
          child: Text(l10n.insights_map_card_openTrack),
        ),
      ],
    );
  }
}

class _GpsTracksLegend extends ConsumerWidget {
  const _GpsTracksLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_gpsTracks;
    // A track with no line (it never got a fix, or its line cannot be
    // read) has no place on the map: it is counted here, once every line
    // has loaded or failed, and never dropped without a word.
    final lines = ref.watch(mapTrackLinesProvider);
    final linesPending = ref.watch(mapTrackLinesPendingProvider);
    return MapLegendBlock.async<MapTracks>(
      title: title,
      value: ref.watch(mapTracksProvider),
      isEmpty: (data) => data.total == 0,
      onRetry: () => ref.invalidate(mapTracksProvider),
      data: (data) {
        final noLine = linesPending
            ? 0
            : data.tracks.where((t) => !lines.containsKey(t.id)).length;
        return MapLegendBlock(
          title: title,
          rows: [
            // The symbol stands for a glyph on the map, so it goes once
            // every track is known to have none.
            if (noLine < data.tracks.length)
              (
                const ExcludeSemantics(
                  child: MapMark(
                    shape: MapMarkShape.glyph,
                    color: MapDataColors.gpsTrack,
                    size: 16,
                    icon: _glyph,
                    semanticsLabel: '',
                  ),
                ),
                l10n.insights_map_legend_trackStart,
              ),
          ],
          notes: [
            if (noLine > 0) l10n.insights_map_legend_tracksNoLine(noLine),
            if (data.dropped > 0)
              l10n.insights_map_legend_capped(data.tracks.length, data.total),
          ],
        );
      },
    );
  }
}
