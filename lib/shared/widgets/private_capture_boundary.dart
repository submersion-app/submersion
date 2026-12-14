import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/shared/widgets/private_content_scope.dart';

/// A [RepaintBoundary] whose snapshot leaves out content that never leaves
/// the device (see [PrivateContentScope]), for a page saved or shared as an
/// image.
///
/// Reach it with a `GlobalKey<PrivateCaptureBoundaryState>` and call
/// [PrivateCaptureBoundaryState.capture].
class PrivateCaptureBoundary extends StatefulWidget {
  const PrivateCaptureBoundary({super.key, required this.child});

  final Widget child;

  @override
  State<PrivateCaptureBoundary> createState() => PrivateCaptureBoundaryState();
}

class PrivateCaptureBoundaryState extends State<PrivateCaptureBoundary> {
  final _boundary = GlobalKey();

  /// Captures still running. The private content stays hidden until the
  /// last one ends: the first to end must not draw it back while another
  /// still waits for its frame.
  int _captures = 0;

  /// Where the page was scrolled when the first running capture hid the
  /// private content. A later one reads the shortened page, so this is the
  /// offset put back once they all end.
  double? _offsetBeforeHiding;

  /// Runs [snapshot] on the boundary once a frame has drawn it with the
  /// private content hidden, then draws that content again. Null when the
  /// boundary is gone by then.
  ///
  /// Waits for that frame rather than for a fixed time: a snapshot taken
  /// before it is drawn would copy the layer that still shows the content.
  /// The page is shorter meanwhile, which can move a page scrolled near its
  /// end, so the scroll offset is put back afterwards.
  Future<T?> capture<T>(
    Future<T> Function(RenderRepaintBoundary boundary) snapshot,
  ) async {
    if (_captures == 0) {
      _offsetBeforeHiding = Scrollable.maybeOf(context)?.position.pixels;
    }
    setState(() => _captures++);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _boundary.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (!mounted || boundary == null) return null;
      return await snapshot(boundary);
    } finally {
      if (!mounted) {
        _captures--;
      } else {
        setState(() => _captures--);
        if (_captures == 0) {
          final offset = _offsetBeforeHiding;
          _offsetBeforeHiding = null;
          if (offset != null) _restoreScroll(offset);
        }
      }
    }
  }

  /// Puts the enclosing scroll view back at [offset] once the page is
  /// drawn at its full length again.
  void _restoreScroll(double offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = Scrollable.maybeOf(context)?.position;
      if (position == null || !position.hasContentDimensions) return;
      position.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: _boundary,
    child: PrivateContentScope(hidden: _captures > 0, child: widget.child),
  );
}
