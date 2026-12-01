import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/backdrop_color.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/utils/mini_profile_geometry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';

/// The dive list's mini profile, marking the profile cursor (issue #5223).
///
/// Wherever the profile cursor is on this dive, set by scrubbing the dive
/// detail page's charts and passed on through [listProfileCursorProvider],
/// a dot marks it on the curve. The mini profile takes no input of its own:
/// taps, drags and scrolls all reach the row and the list as before.
///
/// The curve is the unchanged [DiveProfileMiniChart]; the dot sits in its
/// own layer above it, so a moving cursor repaints only the dot.
class DiveListMiniProfile extends StatelessWidget {
  const DiveListMiniProfile({
    super.key,
    required this.diveId,
    required this.profile,
    required this.height,
    this.color,
  });

  final String diveId;

  /// The series the curve draws: the list's downsampled summary.
  final List<DiveProfilePoint> profile;
  final double height;

  /// The curve's and the dot's colour; [ColorScheme.primary] when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Theme.of(context).colorScheme.primary;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        DiveProfileMiniChart(profile: profile, height: height, color: color),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: _CursorDot(
                diveId: diveId,
                geometry: MiniProfileGeometry.of(profile),
                color: color,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The dot, rebuilt alone when this dive's cursor moves.
class _CursorDot extends ConsumerWidget {
  const _CursorDot({
    required this.diveId,
    required this.geometry,
    required this.color,
  });

  final String diveId;
  final MiniProfileGeometry geometry;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref.watch(
      listProfileCursorProvider.select(
        (cursor) => listCursorSecondsFor(cursor, diveId),
      ),
    );
    if (seconds == null) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        key: const ValueKey('mini-profile-dot'),
        size: constraints.biggest,
        painter: MiniProfileDotPainter(
          center: geometry.dotOffset(seconds, constraints.biggest),
          color: color,
          // The ring punches out of the row's own card fill.
          outline: backdropColorOf(context),
        ),
      ),
    );
  }
}

/// Paints the cursor's dot at [center]: [color] with an [outline] ring, so
/// it reads on the curve's own fill and on a photo or map card background.
class MiniProfileDotPainter extends CustomPainter {
  const MiniProfileDotPainter({
    required this.center,
    required this.color,
    required this.outline,
  });

  final Offset center;
  final Color color;
  final Color outline;

  static const double radius = 3.5;
  static const double outlineWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(center, radius + outlineWidth, Paint()..color = outline);
    canvas.drawCircle(center, radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(MiniProfileDotPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.color != color ||
      oldDelegate.outline != outline;
}
