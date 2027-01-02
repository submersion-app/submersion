import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';

/// How strong each ring is drawn, nearest first: fainter outward, but the
/// faintest still about 3:1 against a light basemap. The outer ring is the
/// one a remote site is judged by.
const List<double> _ringAlpha = [1, 0.8, 0.6];

/// The least a ring's radius is on screen, in pixels, for it to carry its
/// distance: under this the text would not fit inside the ring it names.
const double _labelMinRadius = 48;

/// The box a ring's distance is laid out in at the default text size.
const Size _labelSize = Size(72, 22);

/// Metres to a degree of latitude, for placing a ring's label at its top.
const double _metersPerDegree = 111320;

/// Metres across one pixel at the equator at zoom 0 (256 px tiles).
const double _equatorMetersPerPixel = 156543.03392;

final StrokePattern _dashes = StrokePattern.dashed(segments: const [8, 6]);

/// The distance rings around the chambers that treat divers (issue #6306):
/// dashed, in the layer's hue over a light casing so they read on any
/// basemap, fainter outward, each with its distance once at its top.
///
/// True distances on the ground, drawn as lines so a ring that crosses the
/// date line can be cut there. Straight-line distance, never travel time.
class ChamberRings extends StatefulWidget {
  const ChamberRings({
    super.key,
    required this.chambers,
    required this.radii,
    required this.labels,
  });

  /// The chambers to ring: those that treat divers.
  final List<MapChamber> chambers;

  /// Ring radii in metres, nearest first, and each ring's text.
  final List<double> radii;
  final List<String> labels;

  @override
  State<ChamberRings> createState() => _ChamberRingsState();
}

class _ChamberRingsState extends State<ChamberRings> {
  List<MapChamber>? _chambers;
  List<double>? _radii;
  List<Polyline>? _casing;
  List<Polyline>? _lines;

  void _build() {
    _chambers = widget.chambers;
    _radii = widget.radii;
    final casing = <Polyline>[], lines = <Polyline>[];
    for (final chamber in widget.chambers) {
      for (var i = 0; i < widget.radii.length; i++) {
        final alpha = _ringAlpha[math.min(i, _ringAlpha.length - 1)];
        for (final points in chamberRingLines(
          chamber.position,
          widget.radii[i],
        )) {
          casing.add(
            Polyline(
              points: points,
              strokeWidth: 3.5,
              color: MapDataColors.outline.withValues(alpha: alpha * 0.8),
            ),
          );
          lines.add(
            Polyline(
              points: points,
              strokeWidth: 1.5,
              color: MapDataColors.chambers.withValues(alpha: alpha),
              pattern: _dashes,
            ),
          );
        }
      }
    }
    _casing = casing;
    _lines = lines;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.chambers.isEmpty) return const SizedBox.shrink();
    // The lines are built once per data, not per camera frame: only the
    // labels below depend on the zoom.
    if (!identical(widget.chambers, _chambers) ||
        !identical(widget.radii, _radii)) {
      _build();
    }
    final zoom = MapCamera.of(context).zoom;
    final theme = Theme.of(context);
    // The chip grows with the diver's text size, up to twice: a fixed box
    // would cut the distance off, on the layer where it is the message.
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final labels = <Marker>[];
    for (final chamber in widget.chambers) {
      final latitude = chamber.position.latitude;
      final metersPerPixel =
          _equatorMetersPerPixel *
          math.cos(latitude * math.pi / 180) /
          math.pow(2, zoom);
      for (var i = 0; i < widget.radii.length; i++) {
        final radius = widget.radii[i];
        if (metersPerPixel <= 0 || radius / metersPerPixel < _labelMinRadius) {
          continue;
        }
        final top = latitude + radius / _metersPerDegree;
        // A ring that reaches past the pole has no top to label.
        if (top >= 85) continue;
        labels.add(
          Marker(
            point: LatLng(top, chamber.position.longitude),
            width: _labelSize.width * textScale,
            height: _labelSize.height * textScale,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.s4,
                    vertical: Spacing.s2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(Radii.r6),
                    border: Border.all(color: MapDataColors.chambers),
                  ),
                  child: Text(
                    widget.labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return Stack(
      children: [
        PolylineLayer(
          key: const ValueKey('chamber_ring_casing'),
          polylines: _casing!,
        ),
        PolylineLayer(key: const ValueKey('chamber_rings'), polylines: _lines!),
        if (labels.isNotEmpty)
          MarkerLayer(
            key: const ValueKey('chamber_ring_labels'),
            markers: labels,
          ),
      ],
    );
  }
}
