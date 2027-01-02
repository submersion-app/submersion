import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The dives in each step of the time slider's track, drawn above it: a bar
/// a step, each as wide as its step on the track, so a diver can see where
/// their diving sits before moving a handle. Steps [first] to [last] are
/// the range shown.
///
/// Decoration for the eye: the readout says the numbers.
class MapTimeBars extends StatelessWidget {
  const MapTimeBars({
    super.key,
    required this.dives,
    required this.first,
    required this.last,
  });

  final List<int> dives;
  final int first;
  final int last;

  static const double height = 32;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(double.infinity, height),
        painter: _BarsPainter(
          dives: dives,
          first: first,
          last: last,
          shown: scheme.primary,
          hidden: scheme.outlineVariant,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.dives,
    required this.first,
    required this.last,
    required this.shown,
    required this.hidden,
    required this.rtl,
  });

  final List<int> dives;
  final int first;
  final int last;
  final Color shown;
  final Color hidden;
  final bool rtl;

  /// The shortest bar of a step with a dive, so one dive beside a busy year
  /// still shows.
  static const double _least = 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (dives.isEmpty) return;
    final most = dives.reduce(math.max);
    if (most == 0) return;
    final step = size.width / dives.length;
    // A gap between bars while they are wide enough to have one.
    final gap = step > 4 ? 1.0 : 0.0;
    for (final (i, n) in dives.indexed) {
      if (n == 0) continue;
      final h = math.max(_least, size.height * n / most);
      final left = (rtl ? dives.length - 1 - i : i) * step;
      canvas.drawRect(
        Rect.fromLTWH(left + gap / 2, size.height - h, step - gap, h),
        Paint()..color = i >= first && i <= last ? shown : hidden,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.dives != dives ||
      old.first != first ||
      old.last != last ||
      old.shown != shown ||
      old.hidden != hidden ||
      old.rtl != rtl;
}
