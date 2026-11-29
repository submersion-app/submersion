import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';

/// [value] (0 to 1) as a percentage in the app's locale, rounded down, so a
/// scan never reads 100% while it still has work to do.
String scanPercentText(BuildContext context, double value) {
  final share = value.clamp(0, 1).toDouble();
  // The nudge keeps a whole percent whole: 0.29 * 100 is
  // 28.999999999999996 in binary floating point. It must never carry an
  // unfinished scan up to 100%, so anything short of 1 stops at 99.
  var percent = (share * 100 + _floorNudge).floorToDouble();
  if (share < 1 && percent >= 100) percent = 99;
  return NumberFormat.percentPattern(
    Localizations.localeOf(context).toString(),
  ).format(percent / 100);
}

/// Far below a hundredth of a percent, far above floating-point error.
const double _floorNudge = 1e-9;

/// How far the ring reaches past each side of its icon, into the button's
/// padding: a 24 px icon gets a 32 px ring.
const double _ringOverhang = 4;

/// How far the badge sits out past the icon's right and bottom edges: the
/// whole of the 12 px padding a default 48 px button keeps on the right,
/// and most of it below, so the badge stays inside its own button.
const double _badgeOverhangRight = 12;
const double _badgeOverhangBottom = 10;

/// The badge's type size. labelSmall's 11 px is too wide for "100%" to fit
/// in the button's corner without covering the icon.
const double _badgeFontSize = 9;

/// How far the badge grows with the diver's text size: half as large
/// again keeps it inside the button's corner.
const double _badgeMaxTextScale = 1.5;

/// The widest the badge may be: a default button's width, so with its right
/// edge on the button's right it never reaches past the button's left.
const double _badgeMaxWidth = 48;

/// One trip of the moving highlight round the ring.
const Duration _period = Duration(milliseconds: 1400);

/// Work under way round a toolbar icon (issue #5209): a ring that is always
/// in motion, so it never looks stuck, and, when [value] is known, a badge
/// saying how far the work has got.
///
/// A known [value] fills the ring that far, with a highlight running round
/// it; a null one spins an arc. The ring and badge are painted out into the
/// button's padding round [child], which alone sizes the widget, so the
/// button and the bar it sits on keep their size while work runs (issue
/// #4870).
class ToolbarProgressRing extends StatefulWidget {
  const ToolbarProgressRing({
    super.key,
    required this.child,
    this.value,
    this.accent,
    this.highlight,
  });

  /// The ring's own painted area, for tests.
  static const ringKey = ValueKey('toolbar_progress_ring');

  /// The percentage badge, for tests.
  static const badgeKey = ValueKey('toolbar_progress_badge');

  /// The ring's line: thicker than a default progress indicator's, so it
  /// reads at a glance on a busy photo.
  static const double strokeWidth = 3;

  final Widget child;

  /// How far the work has got, 0 to 1; null when that is not known.
  final double? value;

  /// The ring's and the badge's colour, one that reads on the bar under
  /// them; null takes the theme's primary.
  final Color? accent;

  /// The colour of the moving highlight: the bar's own foreground, which
  /// stands out from the ring's accent on whatever bar it is drawn on. Null
  /// takes the surrounding icon colour.
  final Color? highlight;

  @override
  State<ToolbarProgressRing> createState() => _ToolbarProgressRingState();
}

class _ToolbarProgressRingState extends State<ToolbarProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: _period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still, when the system asks for less motion; the badge still says
    // how far the work has got.
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = widget.value;
    final accent = widget.accent ?? scheme.primary;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        // Under the icon; the icon still sizes the stack.
        Positioned(
          left: -_ringOverhang,
          top: -_ringOverhang,
          right: -_ringOverhang,
          bottom: -_ringOverhang,
          child: RepaintBoundary(
            child: CustomPaint(
              key: ToolbarProgressRing.ringKey,
              painter: _RingPainter(
                motion: _motion,
                value: value?.clamp(0, 1).toDouble(),
                accent: accent,
                // IconTheme.of fills a missing colour from the fallback
                // icon theme, so it never answers null.
                highlight: widget.highlight ?? IconTheme.of(context).color!,
              ),
            ),
          ),
        ),
        widget.child,
        if (value != null)
          Positioned(
            right: -_badgeOverhangRight,
            bottom: -_badgeOverhangBottom,
            child: _Badge(text: scanPercentText(context, value), fill: accent),
          ),
      ],
    );
  }
}

/// The percentage, on the ring's accent [fill].
class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.fill});

  final String text;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Grows with the diver's text, up to [_badgeMaxTextScale], and shrinks
    // to fit when that would carry it past the button's edge and over the
    // next icon on the bar (issue #4870). The button's semantics carry the
    // words at the diver's own size either way.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _badgeMaxTextScale,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _badgeMaxWidth),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DecoratedBox(
            key: ToolbarProgressRing.badgeKey,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
              child: Text(
                text,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: _badgeFontSize,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: foregroundOn(scheme, fill),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.motion,
    required this.value,
    required this.accent,
    required this.highlight,
  }) : super(repaint: motion);

  final Animation<double> motion;
  final double? value;
  final Color accent;
  final Color highlight;

  /// The highlight's length, as a share of the ring.
  static const double _highlightTurn = 0.08;

  /// A spinning arc's length, as a share of the ring, when [value] is null.
  static const double _spinTurn = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = ToolbarProgressRing.strokeWidth;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - stroke) / 2,
    );
    Paint line(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    const top = -math.pi / 2;
    const turn = 2 * math.pi;
    final phase = motion.value * turn;

    // The whole track, faint, so the ring reads as a ring even at 0%.
    canvas.drawArc(rect, 0, turn, false, line(accent.withValues(alpha: 0.3)));
    final known = value;
    if (known != null) {
      // How far the work has got, from the top, clockwise.
      if (known > 0) {
        canvas.drawArc(rect, top, known * turn, false, line(accent));
      }
      // And a highlight running round all of it, so it is plainly alive
      // between updates.
      canvas.drawArc(
        rect,
        top + phase,
        _highlightTurn * turn,
        false,
        line(highlight),
      );
    } else {
      // A spinning arc, its leading end lit.
      final start = top + phase;
      canvas.drawArc(rect, start, _spinTurn * turn, false, line(accent));
      canvas.drawArc(
        rect,
        start + (_spinTurn - _highlightTurn) * turn,
        _highlightTurn * turn,
        false,
        line(highlight),
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.accent != accent || old.highlight != highlight;
}
