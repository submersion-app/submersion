import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/data/services/profile_surface_lead_in.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A compact dive profile chart overlay for the photo viewer.
///
/// Shows the depth profile with a marker indicating where the photo was taken.
/// Designed to be displayed in the corner of full-screen photo views.
class MiniDiveProfileOverlay extends StatelessWidget {
  /// The chart's height.
  static const double height = 100;

  /// The chart's width.
  static const double width = 160;

  /// The dive profile data points.
  final List<DiveProfilePoint> profile;

  /// The elapsed time in seconds when the photo was taken.
  final int photoElapsedSeconds;

  /// The depth in meters when the photo was taken (for label display).
  final double? photoDepthMeters;

  /// App settings for unit formatting.
  final UnitFormatterSettings settings;

  /// Callback when the overlay is tapped (e.g., to dismiss or expand).
  final VoidCallback? onTap;

  const MiniDiveProfileOverlay({
    super.key,
    required this.profile,
    required this.photoElapsedSeconds,
    this.photoDepthMeters,
    required this.settings,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (profile.isEmpty) {
      return const SizedBox.shrink();
    }

    return Semantics(
      label: context.l10n.media_miniProfile_semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: MiniDiveProfileOverlay.width,
          height: MiniDiveProfileOverlay.height,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with depth label
              _buildHeader(context),
              const SizedBox(height: 4),
              // Mini chart
              Expanded(child: _buildMiniChart(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final formatter = UnitFormatter(settings);

    return Row(
      children: [
        Icon(
          Icons.show_chart,
          size: 12,
          color: Colors.white.withValues(alpha: 0.7),
        ),
        const SizedBox(width: 4),
        // Flexible + ellipsis: the card is a fixed 160 px, so a long
        // translation (or the wide test font) must truncate instead of
        // overflowing the row.
        Flexible(
          child: Text(
            context.l10n.media_miniProfile_headerLabel,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const Spacer(),
        if (photoDepthMeters != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.cyan.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              formatter.formatDepth(photoDepthMeters, decimals: 0),
              style: const TextStyle(
                color: Colors.cyan,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMiniChart(BuildContext context) {
    // Calculate bounds
    final sortedProfile = List<DiveProfilePoint>.from(profile)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final maxTime = sortedProfile
        .map((p) => p.timestamp)
        .reduce(math.max)
        .toDouble();
    final maxDepth = sortedProfile.map((p) => p.depth).reduce(math.max);

    // Add padding to max depth for visual clarity
    final chartMaxDepth = maxDepth * 1.1;

    // Create depth line spots with NEGATED depths for proper orientation
    // (fl_chart Y-axis goes up, but we want depth to increase downward)
    // The x-axis starts at 0 but computers do not sample there, so descend
    // from the surface to close the gap (issue #684). Same one-sample-interval
    // rule as the full profile chart.
    final depthSpots = <FlSpot>[
      if (shouldDrawSurfaceLeadIn(sortedProfile)) const FlSpot(0, 0),
      ...sortedProfile.map((p) => FlSpot(p.timestamp.toDouble(), -p.depth)),
    ];

    // Find the depth at the photo timestamp for the marker
    final photoDepth = depthAt(sortedProfile, photoElapsedSeconds);

    // Clamp photo timestamp to valid range for display
    final clampedPhotoTime = photoElapsedSeconds.toDouble().clamp(0.0, maxTime);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Calculate marker position
        final chartWidth = constraints.maxWidth;
        final chartHeight = constraints.maxHeight;

        // X position: percentage of time range
        final xPercent = maxTime > 0 ? clampedPhotoTime / maxTime : 0.5;
        final markerX = chartWidth * xPercent;

        // Y position: percentage of depth range
        // Since chart goes from -chartMaxDepth (bottom) to 0 (top),
        // and photoDepth is positive, we calculate position from top
        final yPercent = chartMaxDepth > 0 ? photoDepth / chartMaxDepth : 0.5;
        final markerY = chartHeight * yPercent;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // The chart
            LineChart(
              LineChartData(
                minX: 0,
                maxX: maxTime,
                minY: -chartMaxDepth, // Deepest point at bottom
                maxY: 0, // Surface at top
                clipData: const FlClipData.all(),
                gridData: const FlGridData(show: false),
                titlesData: const FlTitlesData(show: false),
                borderData: FlBorderData(show: false),
                lineTouchData: const LineTouchData(enabled: false),
                lineBarsData: [
                  // Depth line
                  LineChartBarData(
                    spots: depthSpots,
                    isCurved: true,
                    curveSmoothness: 0.2,
                    color: Colors.cyan.withValues(alpha: 0.8),
                    barWidth: 2,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                    // Fill ABOVE the line (toward surface/zero)
                    aboveBarData: BarAreaData(
                      show: true,
                      color: Colors.cyan.withValues(alpha: 0.15),
                    ),
                  ),
                ],
                extraLinesData: ExtraLinesData(
                  verticalLines: [
                    // Photo timestamp marker line
                    VerticalLine(
                      x: clampedPhotoTime,
                      color: Colors.white.withValues(alpha: 0.5),
                      strokeWidth: 1,
                      dashArray: [3, 3],
                    ),
                  ],
                ),
              ),
              // The marker dot below is a Positioned widget that jumps
              // instantly when the photo changes; without this the marker
              // line would trail it by the default 150ms implicit animation.
              duration: Duration.zero,
            ),

            // Photo marker dot (positioned on top of the chart)
            if (clampedPhotoTime >= 0 && clampedPhotoTime <= maxTime)
              Positioned(
                left: markerX - 6, // Center the 12px dot
                top: markerY - 6,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.cyan, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.cyan.withValues(alpha: 0.5),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.camera_alt,
                    size: 6,
                    color: Colors.cyan,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The depth at [timestamp] seconds, between the [profile] points around
  /// it (sorted by time); the first or last point's outside them.
  static double depthAt(List<DiveProfilePoint> profile, int timestamp) {
    if (profile.isEmpty) return 0;
    if (profile.length == 1) return profile.first.depth;

    // Find bracketing points
    DiveProfilePoint? before;
    DiveProfilePoint? after;

    for (final point in profile) {
      if (point.timestamp <= timestamp) {
        before = point;
      }
      if (point.timestamp >= timestamp && after == null) {
        after = point;
      }
    }

    // Handle edge cases
    if (before == null) return profile.first.depth;
    if (after == null) return profile.last.depth;
    if (before.timestamp == after.timestamp) return before.depth;

    // Linear interpolation
    final ratio =
        (timestamp - before.timestamp) / (after.timestamp - before.timestamp);
    return before.depth + (after.depth - before.depth) * ratio;
  }
}

/// A positioned wrapper for the mini profile overlay.
///
/// Places the overlay in the lower-right corner with animation.
class PositionedMiniProfileOverlay extends StatelessWidget {
  final List<DiveProfilePoint> profile;
  final int photoElapsedSeconds;
  final double? photoDepthMeters;
  final UnitFormatterSettings settings;
  final bool visible;
  final VoidCallback? onTap;

  /// Ticks with a video's playback (issue #5143): the marker then follows
  /// the clip, at [photoElapsedSeconds] plus the playback position, as an
  /// exported video draws it. Null for a photo, which keeps its moment.
  final Listenable? playback;

  /// The playback position; read on each [playback] tick.
  final Duration Function()? positionGetter;

  /// How far in from the viewer's bottom right corner the chart sits.
  static const double margin = 16;

  /// How far up from the viewer's bottom edge the chart reaches.
  static const double reach = margin + MiniDiveProfileOverlay.height;

  /// How far in from the viewer's right edge the chart reaches.
  static const double span = margin + MiniDiveProfileOverlay.width;

  const PositionedMiniProfileOverlay({
    super.key,
    required this.profile,
    required this.photoElapsedSeconds,
    this.photoDepthMeters,
    required this.settings,
    this.visible = true,
    this.onTap,
    this.playback,
    this.positionGetter,
  }) : assert(
         playback == null || positionGetter != null,
         'positionGetter is required with playback',
       );

  @override
  Widget build(BuildContext context) {
    final ticks = playback;
    return Positioned(
      right: margin,
      bottom: margin, // Lower right corner
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        child: AnimatedScale(
          scale: visible ? 1.0 : 0.8,
          duration: const Duration(milliseconds: 200),
          child: ticks == null
              ? _chart(photoElapsedSeconds, photoDepthMeters)
              // Rebuilt only when the playback second changes: the marker
              // steps once a second, as the dive computer face does.
              : _FollowingChart(
                  playback: ticks,
                  secondAt: () =>
                      photoElapsedSeconds +
                      positionGetter!().inMilliseconds ~/ 1000,
                  profile: profile,
                  build: _chart,
                ),
        ),
      ),
    );
  }

  Widget _chart(int seconds, double? depth) => MiniDiveProfileOverlay(
    profile: profile,
    photoElapsedSeconds: seconds,
    photoDepthMeters: depth,
    settings: settings,
    onTap: onTap,
  );
}

/// Rebuilds [build] with the dive second [secondAt] reads, each time
/// [playback] ticks into a new second.
class _FollowingChart extends StatefulWidget {
  const _FollowingChart({
    required this.playback,
    required this.secondAt,
    required this.profile,
    required this.build,
  });

  final Listenable playback;
  final int Function() secondAt;
  final List<DiveProfilePoint> profile;
  final Widget Function(int second, double? depth) build;

  @override
  State<_FollowingChart> createState() => _FollowingChartState();
}

class _FollowingChartState extends State<_FollowingChart> {
  late int _second = widget.secondAt();
  late List<DiveProfilePoint> _sorted = _sort(widget.profile);

  static List<DiveProfilePoint> _sort(List<DiveProfilePoint> profile) =>
      [...profile]..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_tick);
  }

  @override
  void didUpdateWidget(_FollowingChart old) {
    super.didUpdateWidget(old);
    if (old.playback != widget.playback) {
      old.playback.removeListener(_tick);
      widget.playback.addListener(_tick);
    }
    if (!identical(old.profile, widget.profile)) {
      _sorted = _sort(widget.profile);
    }
    _second = widget.secondAt();
  }

  @override
  void dispose() {
    widget.playback.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    final second = widget.secondAt();
    if (second != _second) setState(() => _second = second);
  }

  @override
  Widget build(BuildContext context) =>
      widget.build(_second, MiniDiveProfileOverlay.depthAt(_sorted, _second));
}
