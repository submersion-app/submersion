import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';

/// Bumps once when the diver scrolls a vertical list into its top or bottom
/// edge (issue #5715), for every scrollable below it.
///
/// Listens to the scroll notifications that bubble up, so no list has to
/// take part. A bump needs the diver's own movement, a drag or the fling
/// after it: a programmatic scroll (scroll to top, a restored position) sends
/// no user scroll direction and stays silent. It fires on arriving at an
/// edge, not on staying there: a list that rests at an edge when the gesture
/// starts, or bounces back onto it, does not bump again until it has left.
class ScrollEdgeHaptics extends StatefulWidget {
  const ScrollEdgeHaptics({super.key, required this.child});

  final Widget child;

  @override
  State<ScrollEdgeHaptics> createState() => _ScrollEdgeHapticsState();
}

/// The edge of a scrollable's extent.
enum _Edge { start, end }

/// What one scrollable has done since its gesture began.
class _Track {
  /// The edge the position last arrived at or rested on, null once inside.
  _Edge? edge;

  /// Whether the diver moves the list in the current scroll.
  bool userMoved = false;
}

class _ScrollEdgeHapticsState extends State<ScrollEdgeHaptics> {
  /// Positions within this distance of an edge count as at it.
  static const double _tolerance = 0.5;

  /// Per scrollable, keyed by the context its notifications carry; weak, so a
  /// list that goes takes its entry with it.
  final _tracks = Expando<_Track>();

  late AppHaptics _haptics;

  @override
  Widget build(BuildContext context) {
    _haptics = AppHaptics.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: widget.child,
    );
  }

  bool _onNotification(ScrollNotification notification) {
    final metrics = notification.metrics;
    final scrollable = notification.context;
    if (!_haptics.enabled ||
        scrollable == null ||
        metrics.axis != Axis.vertical ||
        metrics.maxScrollExtent - metrics.minScrollExtent <= _tolerance) {
      return false;
    }
    final track = _tracks[scrollable] ??= _Track();
    switch (notification) {
      case ScrollStartNotification():
        track
          ..userMoved = false
          ..edge = _edgeOf(metrics);
      case UserScrollNotification(:final direction):
        if (direction != ScrollDirection.idle) track.userMoved = true;
      case OverscrollNotification(:final overscroll):
        _arrive(track, overscroll < 0 ? _Edge.start : _Edge.end);
      case ScrollUpdateNotification():
        final edge = _edgeOf(metrics);
        if (edge == null) {
          track.edge = null;
        } else {
          _arrive(track, edge);
        }
      case ScrollEndNotification():
        track.userMoved = false;
      default:
        break;
    }
    return false;
  }

  void _arrive(_Track track, _Edge edge) {
    if (track.edge == edge) return;
    track.edge = edge;
    if (track.userMoved) _haptics.selection();
  }

  static _Edge? _edgeOf(ScrollMetrics metrics) {
    if (metrics.pixels <= metrics.minScrollExtent + _tolerance) {
      return _Edge.start;
    }
    if (metrics.pixels >= metrics.maxScrollExtent - _tolerance) {
      return _Edge.end;
    }
    return null;
  }
}
