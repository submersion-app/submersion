import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// A stretch of a plan's run time, seconds from the start of the dive.
typedef PlanHoverRange = ({int start, int end});

/// The stretch of run time a row of the segment list, a line of the deco
/// schedule or a passage of the route sketch is pointed at, for the other
/// views to highlight (issue #5540). Null when the pointer is on none. The
/// profile's own pointer is [scrubTimeProvider].
final planHoverRangeProvider = StateProvider<PlanHoverRange?>((_) => null);

/// The stretch a touch tapped, held after the finger lifts: a touch screen
/// has no hover, and on a phone the views sit on different tabs. Tapping it
/// again lets go; a change to the plan's segments lets go too, since the
/// times move.
final planPinnedRangeProvider = StateProvider<PlanHoverRange?>((ref) {
  ref.watch(divePlanNotifierProvider.select((s) => s.segments));
  return null;
});

/// Pins [range], or lets go when it is already the pinned one.
void togglePlanPin(StateController<PlanHoverRange?> pin, PlanHoverRange range) {
  pin.state = pin.state == range ? null : range;
}

/// Whether a pointer is a finger or a pen, which pin on a tap, rather than a
/// mouse, which hovers.
bool planPinsOnTap(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.touch || kind == PointerDeviceKind.stylus;

/// Whether the stretch from [start] to [end] is what the pointer is on: it
/// overlaps the hovered [range], holds the profile's [scrub] time, or
/// overlaps the [pinned] one. The live pointer wins over the pin. A moment
/// on the boundary belongs to the stretch that ends there, so a waypoint the
/// profile locks onto marks the segment it ends.
bool planHoverHits({
  required PlanHoverRange? range,
  required double? scrub,
  PlanHoverRange? pinned,
  required int start,
  required int end,
}) {
  final held = range ?? (scrub == null ? pinned : null);
  if (held != null) {
    if (held.end <= held.start) {
      return held.start > start && held.start <= end;
    }
    return math.max(held.start, start) < math.min(held.end, end);
  }
  if (scrub == null) return false;
  return (scrub > start && scrub <= end) || (scrub == 0 && start == 0);
}

/// The range the profile shades: the hovered one, else the pinned one while
/// the profile's own pointer is off it.
PlanHoverRange? planShadedRange({
  required PlanHoverRange? range,
  required double? scrub,
  required PlanHoverRange? pinned,
}) => range ?? (scrub == null ? pinned : null);

/// [planHoverHits] for one stretch, watched so a row rebuilds only when it
/// turns on or off, not on every move of the pointer.
final planHoverHitProvider = Provider.autoDispose.family<bool, (int, int)>(
  (ref, span) => planHoverHits(
    range: ref.watch(planHoverRangeProvider),
    scrub: ref.watch(scrubTimeProvider),
    pinned: ref.watch(planPinnedRangeProvider),
    start: span.$1,
    end: span.$2,
  ),
);

/// The fill a hovered row gets: lighter than a selected one (see
/// docs/developer/ui-conventions.md, "Selection is a fill").
Color planHoverFill(ThemeData theme) =>
    theme.colorScheme.primaryContainer.withValues(alpha: 0.18);

/// A row of one of the plan's views that stands for the run time from
/// [start] to [end]: pointing at it with a mouse tells the other views,
/// tapping it with a finger pins it, and [builder] learns whether any view
/// points at that stretch. The tap is only watched, never taken, so the
/// row's own tap (select, open a stop's minimum) still works.
class PlanHoverTarget extends ConsumerStatefulWidget {
  const PlanHoverTarget({
    super.key,
    required this.start,
    required this.end,
    required this.builder,
  });

  final int start;
  final int end;
  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  ConsumerState<PlanHoverTarget> createState() => _PlanHoverTargetState();
}

class _PlanHoverTargetState extends ConsumerState<PlanHoverTarget> {
  // Read while mounted: dispose may not use ref.
  late final StateController<PlanHoverRange?> _hover;
  late final StateController<PlanHoverRange?> _pin;

  /// Where a finger went down, to tell a tap from a scroll.
  Offset? _down;

  @override
  void initState() {
    super.initState();
    _hover = ref.read(planHoverRangeProvider.notifier);
    _pin = ref.read(planPinnedRangeProvider.notifier);
  }

  PlanHoverRange get _range => (start: widget.start, end: widget.end);

  void _leave() {
    if (_hover.state == _range) _hover.state = null;
  }

  @override
  void dispose() {
    // A row that goes away under the pointer must not leave its stretch lit.
    // Deferred: a provider cannot change while the tree is being rebuilt.
    final range = _range;
    final hover = _hover;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (hover.mounted && hover.state == range) hover.state = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hovered = ref.watch(planHoverHitProvider((widget.start, widget.end)));
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) =>
          _down = planPinsOnTap(event.kind) ? event.position : null,
      onPointerUp: (event) {
        final down = _down;
        _down = null;
        if (down != null && (event.position - down).distance < kTouchSlop) {
          togglePlanPin(_pin, _range);
        }
      },
      onPointerCancel: (_) => _down = null,
      child: MouseRegion(
        onEnter: (_) => _hover.state = _range,
        onExit: (_) => _leave(),
        child: widget.builder(context, hovered),
      ),
    );
  }
}
