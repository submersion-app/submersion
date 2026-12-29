import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// A stretch of a plan's run time, seconds from the start of the dive.
typedef PlanHoverRange = ({int start, int end});

/// The stretches of run time a row of the segment list, a line of the deco
/// schedule or a passage of the route sketch is pointed at, for the other
/// views to highlight (issue #5540). A row of an overhead plan stands for
/// every time the team is in its passage, the way back and the exit
/// included, so it carries several. Null when the pointer is on none. The
/// profile's own pointer is [scrubTimeProvider].
final planHoverRangeProvider = StateProvider<List<PlanHoverRange>?>(
  (_) => null,
);

/// The stretches a touch tapped, held after the finger lifts: a touch
/// screen has no hover, and on a phone the views sit on different tabs.
/// Tapping it again lets go; any edit to the plan lets go too, since the
/// times can move: not only the segments, but the overhead markers, the
/// passage currents, the team pace, the rates and the gases.
final planPinnedRangeProvider = StateProvider<List<PlanHoverRange>?>((ref) {
  ref.watch(divePlanNotifierProvider);
  return null;
});

/// Pins [ranges], or lets go when they are already the pinned ones.
void togglePlanPin(
  StateController<List<PlanHoverRange>?> pin,
  List<PlanHoverRange> ranges,
) {
  pin.state = listEquals(pin.state, ranges) ? null : ranges;
}

/// Whether a pointer is a finger or a pen, which pin on a tap, rather than a
/// mouse, which hovers.
bool planPinsOnTap(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.touch || kind == PointerDeviceKind.stylus;

/// Every stretch of the passages a row from [start] to [end] swims, by
/// [passageSpans] (see `OverheadRoute.passageSpans`): the row's passage is
/// the one it shares most of its time with, so the times of a neighbour it
/// only grazes stay out. Empty when it lies in none.
List<PlanHoverRange> planPassageMoments(
  Map<int, List<PlanHoverRange>> passageSpans,
  int start,
  int end,
) {
  if (end <= start) return const [];
  final result = <PlanHoverRange>[];
  for (final spans in passageSpans.values) {
    final swims = spans.any((s) {
      final shared =
          (end < s.end ? end : s.end) - (start > s.start ? start : s.start);
      final shorter = (end - start) < (s.end - s.start)
          ? end - start
          : s.end - s.start;
      return shared > 0 && shared * 2 >= shorter;
    });
    if (swims) result.addAll(spans);
  }
  return result;
}

/// Whether a row standing for [spans] is what the pointer is on: one of
/// them overlaps a hovered range, holds the profile's [scrub] time, or
/// overlaps a [pinned] range. The live pointer wins over the pin. A moment
/// on the boundary belongs to the stretch that ends there, so a waypoint the
/// profile locks onto marks the segment it ends.
bool planHoverHits({
  required List<PlanHoverRange>? ranges,
  required double? scrub,
  List<PlanHoverRange>? pinned,
  required List<PlanHoverRange> spans,
}) {
  final held = ranges ?? (scrub == null ? pinned : null);
  if (held != null) {
    return held.any(
      (h) => spans.any((s) {
        if (h.end <= h.start) return h.start > s.start && h.start <= s.end;
        return (h.start > s.start ? h.start : s.start) <
            (h.end < s.end ? h.end : s.end);
      }),
    );
  }
  if (scrub == null) return false;
  return spans.any(
    (s) => (scrub > s.start && scrub <= s.end) || (scrub == 0 && s.start == 0),
  );
}

/// The ranges the profile shades: the hovered ones, else the pinned ones
/// while the profile's own pointer is off them.
List<PlanHoverRange>? planShadedRange({
  required List<PlanHoverRange>? ranges,
  required double? scrub,
  required List<PlanHoverRange>? pinned,
}) => ranges ?? (scrub == null ? pinned : null);

/// The stretches a row stands for, as a key that compares by value.
@immutable
class PlanHoverSpans {
  const PlanHoverSpans(this.spans);

  final List<PlanHoverRange> spans;

  @override
  bool operator ==(Object other) =>
      other is PlanHoverSpans && listEquals(other.spans, spans);

  @override
  int get hashCode => Object.hashAll(spans);
}

/// [planHoverHits] for one row, watched so a row rebuilds only when it
/// turns on or off, not on every move of the pointer.
final planHoverHitProvider = Provider.autoDispose.family<bool, PlanHoverSpans>(
  (ref, key) => planHoverHits(
    ranges: ref.watch(planHoverRangeProvider),
    scrub: ref.watch(scrubTimeProvider),
    pinned: ref.watch(planPinnedRangeProvider),
    spans: key.spans,
  ),
);

/// The fill a hovered row gets: lighter than a selected one (see
/// docs/developer/ui-conventions.md, "Selection is a fill").
Color planHoverFill(ThemeData theme) =>
    theme.colorScheme.primaryContainer.withValues(alpha: 0.18);

/// A row of one of the plan's views that stands for the run time from
/// [start] to [end], and for the [related] stretches of the same passage:
/// pointing at it with a mouse tells the other views, tapping it with a
/// finger pins it, and [builder] learns whether any view points at one of
/// those stretches. The tap is only watched, never taken, so the row's own
/// tap (select, open a stop's minimum) still works.
class PlanHoverTarget extends ConsumerStatefulWidget {
  const PlanHoverTarget({
    super.key,
    required this.start,
    required this.end,
    this.related = const [],
    required this.builder,
  });

  final int start;
  final int end;
  final List<PlanHoverRange> related;
  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  ConsumerState<PlanHoverTarget> createState() => _PlanHoverTargetState();
}

class _PlanHoverTargetState extends ConsumerState<PlanHoverTarget> {
  // Read while mounted: dispose may not use ref.
  late final StateController<List<PlanHoverRange>?> _hover;

  /// Read fresh on each use: the pin provider is rebuilt on every plan
  /// edit, which disposes the controller it had.
  StateController<List<PlanHoverRange>?> get _pin =>
      ref.read(planPinnedRangeProvider.notifier);

  /// Where a finger went down, to tell a tap from a scroll.
  Offset? _down;

  /// The stretches this row put in the hover, so leaving clears exactly
  /// those, even when the row's times moved while the pointer rested on it.
  List<PlanHoverRange>? _set;

  @override
  void initState() {
    super.initState();
    _hover = ref.read(planHoverRangeProvider.notifier);
  }

  List<PlanHoverRange> get _spans {
    final own = (start: widget.start, end: widget.end);
    return [own, ...widget.related.where((s) => s != own)];
  }

  void _enter() {
    final spans = _spans;
    _set = spans;
    _hover.state = spans;
  }

  void _leave() {
    if (_set != null && listEquals(_hover.state, _set)) _hover.state = null;
    _set = null;
  }

  @override
  void didUpdateWidget(PlanHoverTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final set = _set;
    if (set == null || listEquals(set, _spans)) return;
    // The times moved under a resting pointer: point at the new ones.
    // Deferred: a provider cannot change while the tree is being rebuilt.
    final spans = _spans;
    _set = spans;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && listEquals(_hover.state, set)) _hover.state = spans;
    });
  }

  @override
  void dispose() {
    // A row that goes away under the pointer must not leave its stretch lit.
    // Deferred: a provider cannot change while the tree is being rebuilt.
    final spans = _set;
    final hover = _hover;
    if (spans != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hover.mounted && listEquals(hover.state, spans)) {
          hover.state = null;
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spans = _spans;
    final hovered = ref.watch(planHoverHitProvider(PlanHoverSpans(spans)));
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) =>
          _down = planPinsOnTap(event.kind) ? event.position : null,
      onPointerUp: (event) {
        final down = _down;
        _down = null;
        if (down != null && (event.position - down).distance < kTouchSlop) {
          togglePlanPin(_pin, _spans);
        }
      },
      onPointerCancel: (_) => _down = null,
      child: MouseRegion(
        onEnter: (_) => _enter(),
        onExit: (_) => _leave(),
        child: widget.builder(context, hovered),
      ),
    );
  }
}
