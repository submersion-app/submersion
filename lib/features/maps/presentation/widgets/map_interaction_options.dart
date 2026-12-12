import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Interaction settings for the maps that allow two-finger rotation.
///
/// `flutter_map` looks like it already guards rotation: [InteractionOptions]
/// ships a `rotationThreshold` of 20 degrees. It does not. The threshold is
/// only ever consulted while a multi-finger gesture race is running, and
/// `enableMultiFingerGestureRace` defaults to false, so the rotate handler runs
/// on every scale update and engages the moment the angle between the fingers
/// is anything but zero. Two fingers never spread at a perfectly constant
/// angle, so every pinch twisted the map a few degrees (issue #1067).
///
/// Turning the race on makes those thresholds live, so the first few
/// millimetres of a two-finger gesture decide what it is: a pinch commits to
/// zoom and pan, and a twist has to reach [_rotationThresholdDegrees] before it
/// rotates anything. The trade-off is that a gesture can no longer start as a
/// zoom and become a rotation partway through, which is the whole point.
///
/// Maps that should never rotate do not need this: they use
/// [northUpMapInteraction], and a locked map is built by
/// [LockedMapInteraction].
const InteractionOptions rotatableMapInteraction = InteractionOptions(
  enableMultiFingerGestureRace: true,
  rotationThreshold: _rotationThresholdDegrees,
  // Once a twist is deliberate enough to win, hand the rest of the gesture
  // back to zoom and pan so the same two fingers can still do everything. Only
  // the reverse order is blocked, which is what stops the incidental rotation.
  rotationWinGestures: MultiFingerGesture.all,
  pinchZoomThreshold: _pinchZoomThresholdZoomLevels,
  pinchMoveThreshold: _pinchMoveThresholdPixels,
);

/// How far the line between two fingers must twist before the gesture counts
/// as a rotation. Roughly the deliberate quarter-turn of the wrist that Google
/// Maps asks for, and far beyond the few degrees a pinch wobbles through.
const double _rotationThresholdDegrees = 15.0;

/// How far a pinch must scale before it counts as a zoom, in zoom levels.
///
/// `flutter_map` defaults this to 0.5, which is a 41% change in finger
/// separation: with the race enabled that would leave the map inert for most
/// of a pinch. 0.05 is about 3.5%, so zoom claims the gesture almost
/// immediately and rotation loses cleanly.
const double _pinchZoomThresholdZoomLevels = 0.05;

/// How far the midpoint between two fingers must travel before the gesture
/// counts as a two-finger pan, in logical pixels. Lowered from the package
/// default of 40 for the same reason as the zoom threshold: under a race, a
/// large threshold reads as lag.
const double _pinchMoveThresholdPixels = 12.0;

/// Interaction settings for a map a diver can move but never turn: [flags]
/// (every gesture by default) less [InteractiveFlag.rotate].
///
/// Clearing the rotate flag alone stops the two-finger twist, not the turn a
/// click or drag gives with a Control key held, which `flutter_map` runs
/// whatever the flags say. These maps carry no compass to put north back
/// up, so that turn is switched off as well. The keyboard keeps its arrow
/// key panning, as the map is one a diver moves.
InteractionOptions northUpMapInteraction({int flags = InteractiveFlag.all}) =>
    InteractionOptions(
      flags: flags & ~InteractiveFlag.rotate,
      cursorKeyboardRotationOptions: CursorKeyboardRotationOptions.disabled(),
    );

/// Builds a locked map: one that shows a place and never moves, whatever
/// the hand or the keyboard does. [builder] gets the map's interaction
/// settings and passes them to its `MapOptions`.
///
/// [InteractiveFlag.none] alone does not lock a map. `flutter_map` has two
/// ways to move a camera that ignore the flags:
///
/// * The keyboard. The default [KeyboardOptions] focus the map as it is
///   built and pan it with the arrow keys.
/// * The cursor with a Control key held. A click turns the map to the
///   cursor and a drag turns it with the cursor, and while the key is down
///   the click is not reported as a tap either, so a map that opens
///   something on a tap does nothing.
///
/// Both are switched off. A locked map also takes no keyboard focus:
/// `flutter_map` gives a map with no focus node of its own a focusable one,
/// which made every locked map a stop for Tab and the arrow keys with
/// nothing to do there. One focus node cannot serve two maps, so each map
/// gets its own from this widget, which never takes focus. What the map
/// holds, such as its tile credits button, still can.
class LockedMapInteraction extends StatefulWidget {
  const LockedMapInteraction({super.key, required this.builder});

  /// Builds the map with [locked] as its `interactionOptions`.
  final Widget Function(InteractionOptions locked) builder;

  @override
  State<LockedMapInteraction> createState() => _LockedMapInteractionState();
}

class _LockedMapInteractionState extends State<LockedMapInteraction> {
  final FocusNode _focus = FocusNode(
    debugLabel: 'LockedMap',
    skipTraversal: true,
    canRequestFocus: false,
  );

  late final InteractionOptions _locked = InteractionOptions(
    flags: InteractiveFlag.none,
    keyboardOptions: KeyboardOptions(
      enableArrowKeysPanning: false,
      performLeapTriggerDuration: null,
      autofocus: false,
      focusNode: _focus,
    ),
    cursorKeyboardRotationOptions: CursorKeyboardRotationOptions.disabled(),
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_locked);
}
