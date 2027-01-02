import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/master_pane_width_provider.dart';

/// Width of the draggable divider between the master and detail panes.
const double kMasterPaneResizeHandleWidth = 8;

/// How far a mouse has to move before a press on the divider is a drag.
///
/// Flutter's own distance is one pixel, so the smallest twitch in a double
/// click would resize the list instead of resetting it.
const double _kDragSlop = 4;

/// Draggable divider between the master and detail panes. A double click
/// puts the default width back.
class MasterPaneResizeHandle extends ConsumerStatefulWidget {
  const MasterPaneResizeHandle({super.key, required this.maxWidth});

  /// The widest the master pane can be in this window.
  final double maxWidth;

  @override
  ConsumerState<MasterPaneResizeHandle> createState() =>
      _MasterPaneResizeHandleState();
}

/// A drag in progress: the notifier it resizes, the width the diver wanted
/// and the width on screen when it began, and how far it has moved since.
typedef _Drag = ({
  MasterPaneWidthNotifier notifier,
  double wanted,
  double shown,
  double moved,
});

class _MasterPaneResizeHandleState
    extends ConsumerState<MasterPaneResizeHandle> {
  _Drag? _drag;

  void _start() {
    final wanted = ref.read(masterPaneWidthProvider);
    _drag = (
      notifier: ref.read(masterPaneWidthProvider.notifier),
      wanted: wanted,
      shown: wanted.clamp(kMasterPaneMinWidth, widget.maxWidth),
      moved: 0,
    );
  }

  /// Measures from where the drag began, not from the last movement. The
  /// window may be too small for the wanted width, or become so during the
  /// drag. A drag that ends where the wanted width would put the divider in
  /// this window, a wobble at the limit included, leaves that width alone.
  void _update(double delta) {
    final drag = _drag;
    if (drag == null) return;
    final moved = drag.moved + delta;
    _drag = (
      notifier: drag.notifier,
      wanted: drag.wanted,
      shown: drag.shown,
      moved: moved,
    );
    final next = (drag.shown + moved).clamp(
      kMasterPaneMinWidth,
      widget.maxWidth,
    );
    final shownIfKept = drag.wanted.clamp(kMasterPaneMinWidth, widget.maxWidth);
    drag.notifier.resize(next == shownIfKept ? drag.wanted : next);
  }

  void _end() {
    final drag = _drag;
    _drag = null;
    if (drag != null) unawaited(drag.notifier.save());
  }

  /// A whole drag of [delta] in one go, for a screen reader.
  void _step(double delta) {
    _start();
    _update(delta);
    _end();
  }

  @override
  void dispose() {
    // The window became too narrow for a split view, or the page changed,
    // with the button still down: no drag end comes any more.
    if (_drag?.notifier.mounted ?? false) _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reset = ref.read(masterPaneWidthProvider.notifier).reset;
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    return Semantics(
      label: context.l10n.accessibility_label_resizeMasterPane,
      // A double click is not something a screen reader can offer.
      customSemanticsActions: {
        CustomSemanticsAction(
          label: context.l10n.accessibility_label_resetMasterPaneWidth,
        ): reset,
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: RawGestureDetector(
          key: const Key('master-detail-resize-handle'),
          behavior: HitTestBehavior.opaque,
          semantics: _DividerSemantics(_step),
          gestures: {
            _DividerDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_DividerDragRecognizer>(
                  () => _DividerDragRecognizer(debugOwner: this),
                  (recognizer) => recognizer
                    ..onStart = ((_) => _start())
                    ..onUpdate = ((details) => _update(details.delta.dx))
                    ..onEnd = ((_) => _end())
                    // Counting from the press keeps the divider under the
                    // pointer although the drag waits for its slop.
                    ..dragStartBehavior = DragStartBehavior.down
                    // Also with no other gesture left to compete with, as
                    // for a trackpad scrolling over the divider: its slight
                    // sideways drift is not a drag.
                    ..onlyAcceptDragOnThreshold = true
                    ..gestureSettings = gestureSettings,
                ),
            DoubleTapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  DoubleTapGestureRecognizer
                >(
                  () => DoubleTapGestureRecognizer(debugOwner: this),
                  (recognizer) => recognizer
                    ..onDoubleTap = reset
                    ..gestureSettings = gestureSettings,
                ),
          },
          child: const SizedBox(
            width: kMasterPaneResizeHandleWidth,
            child: Center(child: VerticalDivider(width: 1, thickness: 1)),
          ),
        ),
      ),
    );
  }
}

/// A horizontal drag that waits for [_kDragSlop], or for the device's own
/// distance where that is longer, as it is for a finger.
class _DividerDragRecognizer extends HorizontalDragGestureRecognizer {
  _DividerDragRecognizer({super.debugOwner});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      globalDistanceMoved.abs() > _kDragSlop &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
}

/// Offers the drag to a screen reader as scroll actions. Flutter does so by
/// itself only for its own recognizer types, not for [_DividerDragRecognizer].
class _DividerSemantics extends SemanticsGestureDelegate {
  const _DividerSemantics(this.onStep);

  final ValueChanged<double> onStep;

  @override
  void assignSemantics(RenderSemanticsGestureHandler renderObject) {
    renderObject.onHorizontalDragUpdate = (details) => onStep(details.delta.dx);
  }
}
