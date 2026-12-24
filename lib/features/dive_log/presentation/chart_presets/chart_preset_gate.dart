import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';

/// Tells the chart state which dive a profile chart shows, so the chart
/// preset that dive calls for is the one loaded (issue #5504).
///
/// The chart state is one app-wide value and cannot be written while a
/// widget builds, so the dive is announced after the frame that first shows
/// it. Announcing it can change what the chart draws (load another preset,
/// or mask the chart while a deco verdict loads); when it would, [child] is
/// kept in the tree but not painted for that one frame, so the chart never
/// draws the previous dive's lines over this dive. A diver with no named
/// presets, and any dive that calls for the preset already loaded, never
/// gets a held frame.
///
/// Wraps the chart on every surface that picks presets: the dive page (and
/// its pinned strip), the fullscreen profile and the dive list's profile
/// panel. Inert under [ChartPresetSurface.none].
class ChartPresetGate extends ConsumerStatefulWidget {
  const ChartPresetGate({super.key, required this.dive, required this.child});

  /// The dive on this surface, with its tanks: the helium condition of a
  /// preset rule reads them.
  final Dive dive;

  final Widget child;

  /// Whether [context] is inside a chart that picks presets. The chart
  /// options show the preset row only there: a chart with no gate (the Dive
  /// Lab's) draws whatever is loaded and offers no presets.
  static bool isAbove(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ChartPresetGateScope>() != null;

  @override
  ConsumerState<ChartPresetGate> createState() => _ChartPresetGateState();
}

/// Marks the subtree of a [ChartPresetGate] that picks presets.
class _ChartPresetGateScope extends InheritedWidget {
  const _ChartPresetGateScope({required super.child});

  @override
  bool updateShouldNotify(_ChartPresetGateScope oldWidget) => false;
}

class _ChartPresetGateState extends ConsumerState<ChartPresetGate> {
  /// The dive this surface last told the chart state about. A dive rebuilt
  /// with new details (an edit, a re-import) keeps its id and is not
  /// announced again: it is resolved once per showing.
  String? _announcedDiveId;

  /// Kept for [dispose], where `ref` can no longer be read.
  ProfileLegend? _legend;

  @override
  void dispose() {
    _legend?.releaseGate(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(chartPresetSurfaceProvider) == ChartPresetSurface.none) {
      return widget.child;
    }
    var hold = false;
    if (_announcedDiveId != widget.dive.id) {
      final legend = ref.read(profileLegendProvider.notifier);
      _legend = legend;
      hold = legend.wouldChangeFor(ChartPresetDiveFacts.of(widget.dive));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // The dive as it is now: it may have changed again within the frame.
        final facts = ChartPresetDiveFacts.of(widget.dive);
        legend.announceDive(this, facts);
        if (_announcedDiveId != facts.diveId) {
          setState(() => _announcedDiveId = facts.diveId);
        }
      });
    }
    // Always the same wrapper, so the chart keeps its place in the tree, and
    // its zoom and cursor, when a held frame ends.
    return _ChartPresetGateScope(
      child: Visibility.maintain(visible: !hold, child: widget.child),
    );
  }
}
