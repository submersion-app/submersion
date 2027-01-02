import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// The chart's pointer region, which takes the chart cursor along when it
/// goes. [MouseRegion.onExit] is not called for a region removed under the
/// pointer, and a cursor left behind holds every view that follows it.
class PlanChartScrubRegion extends ConsumerStatefulWidget {
  const PlanChartScrubRegion({
    super.key,
    required this.onExit,
    required this.child,
  });

  final VoidCallback onExit;
  final Widget child;

  @override
  ConsumerState<PlanChartScrubRegion> createState() =>
      _PlanChartScrubRegionState();
}

class _PlanChartScrubRegionState extends ConsumerState<PlanChartScrubRegion> {
  // Read while mounted: dispose may not use ref.
  late final StateController<double?> _scrub;

  @override
  void initState() {
    super.initState();
    _scrub = ref.read(scrubTimeProvider.notifier);
  }

  @override
  void dispose() {
    // Deferred: a provider cannot change while the tree is being rebuilt.
    final scrub = _scrub;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scrub.mounted) scrub.state = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MouseRegion(onExit: (_) => widget.onExit(), child: widget.child);
}
