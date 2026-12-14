import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:submersion/core/theme/record_pencil_colors.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/haptics/charge_haptics.dart';

/// Wraps a list row so that holding it opens the record for editing
/// (issue #5732).
///
/// After [holdDelay] a ring appears under the finger and fills over
/// [fillTime], with haptics that ramp up like charging ([ChargeHaptics]).
/// When it is full, [onEdit] runs. Letting go early, or moving the finger
/// away, runs the ring back and does nothing; before [holdDelay] the row's
/// own tap and the list's scroll work as ever.
///
/// With a null [onEdit] (multi-select active, or nothing to edit) the row is
/// returned unchanged, without a recognizer. The gesture answers touch and
/// stylus only; screen readers get an "Edit" action instead of the hold.
class HoldToEdit extends StatefulWidget {
  const HoldToEdit({super.key, required this.onEdit, required this.child});

  /// How long the finger rests before the ring appears.
  static const Duration holdDelay = Duration(milliseconds: 300);

  /// How long the ring takes to fill.
  static const Duration fillTime = Duration(milliseconds: 800);

  /// The ring's outer diameter.
  static const double ringSize = 64;

  /// The ring's stroke width.
  static const double ringStroke = 5;

  /// Finds the ring while it shows.
  static const Key ringKey = ValueKey('hold-to-edit-ring');

  /// Opens the record for editing, or null to leave the row as it is.
  final VoidCallback? onEdit;

  final Widget child;

  @override
  State<HoldToEdit> createState() => _HoldToEditState();
}

class _HoldToEditState extends State<HoldToEdit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: HoldToEdit.fillTime,
  )..addListener(_onFill);

  OverlayEntry? _ring;
  Offset _origin = Offset.zero;
  ChargeHaptics? _haptics;

  /// A hold is under way and has not yet opened the editor.
  bool _charging = false;

  @override
  void didUpdateWidget(HoldToEdit oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The row lost its editor mid-hold (multi-select turned on): drop the
    // charge rather than finish it with a detent that opens nothing.
    if (widget.onEdit == null) _cancel();
  }

  @override
  void dispose() {
    _removeRing();
    _fill.dispose();
    super.dispose();
  }

  void _start(LongPressStartDetails details) {
    final onEdit = widget.onEdit;
    if (onEdit == null) return;
    _origin = details.globalPosition;
    _haptics = ChargeHaptics(
      AppHaptics.of(context),
      fillTime: HoldToEdit.fillTime,
    );
    _charging = true;
    _showRing();
    _fill.forward(from: 0);
  }

  void _move(LongPressMoveUpdateDetails details) {
    if (details.offsetFromOrigin.distance > kTouchSlop) _cancel();
  }

  void _end(LongPressEndDetails details) => _cancel();

  void _cancel() {
    if (!_charging) return;
    _charging = false;
    _haptics = null;
    _fill.reverse().whenCompleteOrCancel(() {
      if (!_charging && mounted) _removeRing();
    });
  }

  void _onFill() {
    if (!_charging) return;
    _haptics?.update(_fill.value);
    if (_fill.value < 1) return;
    _charging = false;
    _haptics = null;
    _removeRing();
    _fill.value = 0;
    widget.onEdit?.call();
  }

  void _showRing() {
    _removeRing();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    // The display size setting scales the app (DisplayZoomScope), so the
    // overlay's coordinates differ from the screen's: place the ring in the
    // overlay's own space, under the finger.
    final box = overlay.context.findRenderObject();
    final center = box is RenderBox ? box.globalToLocal(_origin) : _origin;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: center.dx - HoldToEdit.ringSize / 2,
        top: center.dy - HoldToEdit.ringSize / 2,
        width: HoldToEdit.ringSize,
        height: HoldToEdit.ringSize,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _fill,
            builder: (context, _) {
              // Reduced motion: the ring fills in quarters, not a sweep.
              final value = reduceMotion
                  ? (_fill.value * 4).floor() / 4
                  : _fill.value;
              return _ChargeRing(key: HoldToEdit.ringKey, progress: value);
            },
          ),
        ),
      ),
    );
    _ring = entry;
    overlay.insert(entry);
  }

  void _removeRing() {
    _ring?.remove();
    _ring = null;
  }

  @override
  Widget build(BuildContext context) {
    final onEdit = widget.onEdit;
    // The same widgets with or without an editor, so turning multi-select on
    // or off keeps every row's state; without one there is no recognizer and
    // no action, and the row behaves as if unwrapped.
    return Semantics(
      customSemanticsActions: onEdit == null
          ? null
          : {
              CustomSemanticsAction(label: context.l10n.common_action_edit):
                  onEdit,
            },
      child: RawGestureDetector(
        gestures: onEdit == null
            ? const {}
            : {
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      LongPressGestureRecognizer
                    >(
                      () => LongPressGestureRecognizer(
                        duration: HoldToEdit.holdDelay,
                        supportedDevices: const {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.stylus,
                        },
                        debugOwner: this,
                      ),
                      (recognizer) => recognizer
                        ..onLongPressStart = _start
                        ..onLongPressMoveUpdate = _move
                        ..onLongPressEnd = _end
                        ..onLongPressCancel = _cancel,
                    ),
              },
        child: widget.child,
      ),
    );
  }
}

/// The charging ring: a track, an arc filled to [progress], and the record
/// pencil in the middle, in the editing colours.
class _ChargeRing extends StatelessWidget {
  const _ChargeRing({super.key, required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pencil = RecordPencilColors.of(context);
    // The record pencil's own pairs, which its contrast tests hold: the
    // glyph on the disc, and against the page the gold ring in light mode
    // and the yellow disc colour in dark mode.
    final arc = theme.brightness == Brightness.light
        ? pencil.outline
        : pencil.fill;
    return Opacity(
      // Fades in over the first tenth, so the ring does not pop up.
      opacity: (progress * 10).clamp(0.0, 1.0),
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress,
          disc: pencil.fill,
          track: theme.colorScheme.outlineVariant,
          arc: arc,
        ),
        child: Center(child: Icon(Icons.edit, color: pencil.onFill)),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.disc,
    required this.track,
    required this.arc,
  });

  final double progress;
  final Color disc;
  final Color track;
  final Color arc;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - HoldToEdit.ringStroke) / 2;
    // The disc sits inside the ring with a gap, so the arc stands off it.
    canvas.drawCircle(
      center,
      radius - HoldToEdit.ringStroke * 1.5,
      Paint()..color = disc,
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = HoldToEdit.ringStroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, stroke..color = track);
    if (progress <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      stroke..color = arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.disc != disc ||
      old.track != track ||
      old.arc != arc;
}
