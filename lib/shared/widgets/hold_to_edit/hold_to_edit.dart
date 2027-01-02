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
/// With a null [onEdit] (multi-select active, or nothing to edit) the row
/// keeps the same wrappers, so it keeps its state, but they register no
/// recognizer and no action: the row behaves as if unwrapped. The gesture answers touch and
/// stylus only; screen readers get an "Edit" action instead of the hold.
///
/// The hold skips the lock that keeps a record from being changed by
/// accident, so it is the diver's choice: it works only while the nearest
/// [HoldToEditScope] allows it, and otherwise the row behaves as with a null
/// [onEdit].
class HoldToEdit extends StatefulWidget {
  const HoldToEdit({
    super.key,
    required this.onEdit,
    required this.child,
    this.delay = holdDelay,
    this.cardLabel,
  });

  /// How long the finger rests on a list row before the ring appears.
  static const Duration holdDelay = Duration(milliseconds: 300);

  /// How long the finger rests on a record page's card before the ring
  /// appears: past the 500 ms a long press of its own takes, so a copyable
  /// row, the profile's cursor or a map inside the card keeps its gesture
  /// (issue #5746).
  static const Duration cardHoldDelay = Duration(milliseconds: 600);

  /// How long the ring takes to fill.
  static const Duration fillTime = Duration(milliseconds: 800);

  /// The ring's outer diameter: wide enough that its edge and the fill
  /// growing towards it stay visible around the finger.
  static const double ringSize = 160;

  /// The stroke of the ring's edge and of the fill's front.
  static const double ringStroke = 3;

  /// The diameter of the pencil badge at the top of the ring.
  static const double badgeSize = 28;

  /// Finds the ring while it shows.
  static const Key ringKey = ValueKey('hold-to-edit-ring');

  /// Opens the record for editing, or null to leave the row as it is.
  final VoidCallback? onEdit;

  /// How long the finger rests before the ring appears.
  final Duration delay;

  /// The card's title, for a hold on a record page's card (issue #5746):
  /// while the card can be held, its Edit action sits on a node of its own
  /// named after the card, and the card's rows keep their own nodes. Null
  /// for a list row, which reads as one with its Edit action.
  final String? cardLabel;

  final Widget child;

  @override
  State<HoldToEdit> createState() => _HoldToEditState();
}

class _HoldToEditState extends State<HoldToEdit>
    with SingleTickerProviderStateMixin {
  // Preserve: with animations turned off Flutter would run a normal
  // controller at 5 % of its time, turning the hold into a short touch. The
  // ring shows reduced motion by filling in quarters instead.
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: HoldToEdit.fillTime,
    animationBehavior: AnimationBehavior.preserve,
  )..addListener(_onFill);

  OverlayEntry? _ring;
  Offset _origin = Offset.zero;
  ChargeHaptics? _haptics;

  /// The editor the hold started for: a list that rebuilds this row for
  /// another record during the hold does not open that one.
  VoidCallback? _onEdit;

  /// A hold is under way and has not yet opened the editor.
  bool _charging = false;

  /// The editor a hold may open: [HoldToEdit.onEdit] while the diver's
  /// setting allows holding, otherwise none.
  VoidCallback? get _editor =>
      HoldToEditScope.enabledOf(context) ? widget.onEdit : null;

  @override
  void didUpdateWidget(HoldToEdit oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The row lost its editor mid-hold (multi-select turned on): drop the
    // charge rather than finish it with a detent that opens nothing.
    if (widget.onEdit == null) _cancel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The setting was turned off mid-hold: drop the charge the same way.
    if (_editor == null) _cancel();
  }

  @override
  void dispose() {
    _removeRing();
    _fill.dispose();
    super.dispose();
  }

  void _start(LongPressStartDetails details) {
    final onEdit = _editor;
    if (onEdit == null) return;
    _onEdit = onEdit;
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
    _onEdit = null;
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
    final onEdit = _onEdit;
    _onEdit = null;
    onEdit?.call();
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
    final onEdit = _editor;
    // The same widgets with or without an editor, so turning multi-select or
    // the setting on or off keeps every row's state; without one there is no
    // recognizer and no action, and the row behaves as if unwrapped.
    final cardLabel = onEdit == null ? null : widget.cardLabel;
    return Semantics(
      container: cardLabel != null,
      explicitChildNodes: cardLabel != null,
      label: cardLabel,
      customSemanticsActions: onEdit == null
          ? null
          : {
              CustomSemanticsAction(label: context.l10n.common_action_edit):
                  onEdit,
            },
      child: RawGestureDetector(
        // Screen readers get the Edit action above instead of the hold; a
        // long press action here would also merge the child's labels.
        excludeFromSemantics: true,
        gestures: onEdit == null
            ? const {}
            : {
                _HoldRecognizer:
                    GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
                      () => _HoldRecognizer(
                        duration: widget.delay,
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

/// Carries the diver's "Hold to edit" setting to every [HoldToEdit].
///
/// The setting is off until the diver turns it on, and without a scope the
/// hold stays off too: the app puts one above every route, so only a widget
/// pumped on its own in a test has none, and that test asks for the hold with
/// a scope of its own.
class HoldToEditScope extends InheritedWidget {
  const HoldToEditScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  /// Whether holding a row or card opens it for editing.
  final bool enabled;

  /// Whether the nearest scope allows the hold; registers [context] as a
  /// dependent of it.
  static bool enabledOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoldToEditScope>()?.enabled ??
      false;

  @override
  bool updateShouldNotify(HoldToEditScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Keeps a control inside a [HoldToEdit] row out of the hold, such as a
/// row's delete button: a finger that lands on it gives the control its own
/// long press (a button's tooltip) instead of charging the editor.
///
/// A press reaches the innermost widgets first, so this marks the pointer
/// before the row's recognizer is asked whether it may track it.
class HoldToEditExclusion extends StatelessWidget {
  const HoldToEditExclusion({super.key, required this.child});

  final Widget child;

  /// The pointers that landed on an excluded control and are still down.
  static final Set<int> _pointers = {};

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _pointers.add(event.pointer),
    onPointerUp: (event) => _pointers.remove(event.pointer),
    onPointerCancel: (event) => _pointers.remove(event.pointer),
    child: child,
  );
}

/// The hold's long press, which leaves alone a pointer that landed on a
/// [HoldToEditExclusion].
class _HoldRecognizer extends LongPressGestureRecognizer {
  _HoldRecognizer({
    required super.duration,
    required super.supportedDevices,
    super.debugOwner,
  });

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      !HoldToEditExclusion._pointers.contains(event.pointer) &&
      super.isPointerAllowed(event);
}

/// The charging ring: a wide circle whose edge marks the goal, and a fill
/// that grows from the finger out to that edge, so the progress shows around
/// the finger whatever covers its middle. A pencil badge at the top says what
/// a full charge does. All in the record pencil's colours, in the pairs its
/// contrast tests hold: the glyph on its disc, and against the page the gold
/// edge in light mode and the yellow fill colour in dark mode.
class _ChargeRing extends StatelessWidget {
  const _ChargeRing({super.key, required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pencil = RecordPencilColors.of(context);
    final edge = theme.brightness == Brightness.light
        ? pencil.outline
        : pencil.fill;
    return Opacity(
      // Fades in over the first tenth, so the ring does not pop up.
      opacity: (progress * 10).clamp(0.0, 1.0),
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress,
          edge: edge,
          fill: pencil.fill,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            width: HoldToEdit.badgeSize,
            height: HoldToEdit.badgeSize,
            decoration: BoxDecoration(
              color: pencil.fill,
              shape: BoxShape.circle,
              border: Border.all(color: pencil.outline),
            ),
            child: Icon(
              Icons.edit,
              size: HoldToEdit.badgeSize * 0.6,
              color: pencil.onFill,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.edge,
    required this.fill,
  });

  final double progress;
  final Color edge;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // The edge runs through the middle of the badge at the top.
    final radius = (size.shortestSide - HoldToEdit.badgeSize) / 2;
    // A faint wash over the whole goal, then the fill growing from the
    // centre, its front drawn firm.
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = fill.withValues(alpha: 0.12),
    );
    if (progress > 0) {
      final front = radius * progress;
      canvas.drawCircle(
        center,
        front,
        Paint()..color = fill.withValues(alpha: 0.5),
      );
      canvas.drawCircle(
        center,
        front,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = HoldToEdit.ringStroke
          ..color = edge,
      );
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = HoldToEdit.ringStroke
        ..color = edge,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.edge != edge || old.fill != fill;
}
