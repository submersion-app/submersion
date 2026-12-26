import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';

// Graphics for the headline tiles, beside the bars and lines in
// home_charts.dart: painted, theme coloured, and read by nobody but the eye,
// since the tile already says its number in words.

/// The quiet colour of a slot, track or day with nothing in it.
Color homeEmptyMarkColor(ColorScheme scheme) =>
    scheme.outlineVariant.withValues(alpha: 0.5);

/// The corners of a mark one to three pixels wide: the smallest radius on the
/// scale would round it into a dot.
const Radius _markCorner = Radius.circular(1);

/// One mark per day, oldest first, today at the right in every language: a
/// tall accent mark where the diver dived, a short faint one otherwise, so
/// the days read by height as well as by colour.
class HomeDayStrip extends StatelessWidget {
  /// Dives on each day, oldest first.
  final List<int> days;

  const HomeDayStrip(this.days, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size.infinite,
      painter: _DayStripPainter(
        days,
        filled: HomePanel.accentOf(context) ?? scheme.primary,
        empty: homeEmptyMarkColor(scheme),
      ),
    );
  }
}

class _DayStripPainter extends CustomPainter {
  final List<int> days;
  final Color filled;
  final Color empty;

  _DayStripPainter(this.days, {required this.filled, required this.empty});

  /// How much of the height a day without a dive takes.
  static const double _emptyShare = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty || size.isEmpty) return;
    final slot = size.width / days.length;
    final gap = math.min(Spacing.s2, slot * 0.35);
    for (var i = 0; i < days.length; i++) {
      final dived = days[i] > 0;
      final height = dived ? size.height : size.height * _emptyShare;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * slot + gap / 2,
            (size.height - height) / 2,
            slot - gap,
            height,
          ),
          _markCorner,
        ),
        Paint()..color = dived ? filled : empty,
      );
    }
  }

  @override
  bool shouldRepaint(_DayStripPainter old) =>
      !listEquals(old.days, days) || old.filled != filled || old.empty != empty;
}

/// A thin track filled to [fraction] (0 to 1) from the reading side, as the
/// bars in the panels below are. With [marker] a tick stands where the fill
/// ends: a place along the way rather than a share of the whole.
class HomeTrack extends StatelessWidget {
  final double fraction;
  final bool marker;

  const HomeTrack(this.fraction, {this.marker = false, super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size.infinite,
      painter: _TrackPainter(
        fraction.clamp(0.0, 1.0),
        filled: HomePanel.accentOf(context) ?? scheme.primary,
        empty: homeEmptyMarkColor(scheme),
        marker: marker ? scheme.onSurface : null,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  final double fraction;
  final Color filled;
  final Color empty;

  /// The tick's colour, or null for none.
  final Color? marker;
  final bool rtl;

  _TrackPainter(
    this.fraction, {
    required this.filled,
    required this.empty,
    required this.marker,
    required this.rtl,
  });

  static const double _thickness = Spacing.s6;
  static const double _markerWidth = Spacing.s2;
  static const double _markerHeight = Spacing.s16;

  /// The least a share above zero draws, so 1 species in 4,000 still shows.
  static const double _leastFill = Spacing.s2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final thickness = math.min(_thickness, size.height);
    final top = (size.height - thickness) / 2;
    final radius = Radius.circular(thickness / 2);
    RRect span(double width) => RRect.fromRectAndRadius(
      Rect.fromLTWH(rtl ? size.width - width : 0, top, width, thickness),
      radius,
    );
    canvas.drawRRect(span(size.width), Paint()..color = empty);
    if (fraction > 0) {
      final width = math.max(fraction * size.width, _leastFill);
      canvas.drawRRect(span(width), Paint()..color = filled);
    }
    if (marker case final color?) {
      final height = math.min(_markerHeight, size.height);
      final along = (rtl ? 1 - fraction : fraction) * size.width;
      final left = math.max(
        0.0,
        math.min(along - _markerWidth / 2, size.width - _markerWidth),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, (size.height - height) / 2, _markerWidth, height),
          _markCorner,
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.fraction != fraction ||
      old.filled != filled ||
      old.empty != empty ||
      old.marker != marker ||
      old.rtl != rtl;
}
