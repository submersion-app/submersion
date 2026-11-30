import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';

/// Shows [diveId]'s profile cursor on the dive list's mini profile (issue
/// #5223).
///
/// The detail charts and cards follow a sample index into [chartProfile]
/// ([profileTrackingIndexProvider]); the list draws its own downsampled
/// series, so it takes the cursor in seconds ([listProfileCursorProvider]).
/// This sits on the detail page, where [chartProfile] is known, and turns
/// each index into the second it stands for. It sits above the sections
/// rather than beside the chart, so it keeps working while the chart has
/// scrolled away behind the pinned strip. One way only: the mini profile is
/// not scrubbable. Adds nothing to [child].
class DiveListCursorBridge extends ConsumerStatefulWidget {
  const DiveListCursorBridge({
    super.key,
    required this.diveId,
    required this.chartProfile,
    required this.child,
  });

  final String diveId;

  /// The series the profile chart draws, as `watchChartProfile` resolves it.
  final List<DiveProfilePoint> chartProfile;
  final Widget child;

  @override
  ConsumerState<DiveListCursorBridge> createState() =>
      _DiveListCursorBridgeState();
}

class _DiveListCursorBridgeState extends ConsumerState<DiveListCursorBridge> {
  /// Bridges mounted per dive. A page rebuilt for the same dive mounts its
  /// new bridge before the old one's clear runs; that clear must then leave
  /// the mark to the new one.
  static final Map<String, int> _mountedPerDive = {};

  /// Kept from [initState]: [dispose] clears the mark after [ref] is gone.
  late final ProviderContainer _container;

  /// The dive this bridge is counted under in [_mountedPerDive]. The page
  /// hands an unkeyed bridge another dive in place, so this can differ from
  /// the old widget's id by the time [didUpdateWidget] or [dispose] runs.
  late String _countedDiveId;

  @override
  void initState() {
    super.initState();
    _container = ref.container;
    _count(widget.diveId);
    // The cursor outlives the page, so one reopened mid-scrub already has
    // an index the listener below will not hear.
    _forwardCurrentAfterFrame();
  }

  @override
  void didUpdateWidget(DiveListCursorBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.diveId != _countedDiveId) {
      // Handed another dive: the dive left behind loses its mark, and the
      // new one may already have a cursor the listener will not hear.
      _uncount(_countedDiveId);
      _count(widget.diveId);
      _forwardCurrentAfterFrame();
    } else if (!identical(oldWidget.chartProfile, widget.chartProfile)) {
      // A new series (another computer made active, or a source that has
      // just loaded) puts the same index at another time.
      _forwardCurrentAfterFrame();
    }
  }

  void _count(String diveId) {
    _countedDiveId = diveId;
    _mountedPerDive.update(diveId, (n) => n + 1, ifAbsent: () => 1);
  }

  /// Takes this bridge off [diveId]'s count and, once no bridge shows that
  /// dive, clears its mark. A page left mid-scrub (another dive opened, the
  /// page popped) may never see its cursor cleared, and the row would keep
  /// the dot. A provider cannot change while the tree is built or torn down,
  /// so clear after the frame.
  void _uncount(String diveId) {
    final container = _container;
    final left = (_mountedPerDive[diveId] ?? 0) - 1;
    if (left > 0) {
      _mountedPerDive[diveId] = left;
    } else {
      _mountedPerDive.remove(diveId);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mountedPerDive.containsKey(diveId)) return;
      try {
        final cursor = container.read(listProfileCursorProvider.notifier);
        if (cursor.state?.diveId == diveId) cursor.state = null;
      } on StateError {
        // The container went with the page (the app or a test tore the
        // scope down): there is no mark left to clear.
      }
    });
  }

  /// [_forward]s the dive's current index. After the frame: no provider may
  /// change mid-build.
  void _forwardCurrentAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _forward(ref.read(profileTrackingIndexProvider(widget.diveId)));
    });
  }

  /// Shows [index] of the chart's series as this dive's mark on the list,
  /// or clears the mark when there is no sample there.
  void _forward(int? index) {
    final diveId = widget.diveId;
    final chartProfile = widget.chartProfile;
    final cursor = ref.read(listProfileCursorProvider.notifier);
    if (index == null || index < 0 || index >= chartProfile.length) {
      // Clear only this dive's mark: another dive's may be showing.
      if (cursor.state?.diveId == diveId) cursor.state = null;
      return;
    }
    final next = (diveId: diveId, seconds: chartProfile[index].timestamp);
    if (cursor.state != next) cursor.state = next;
  }

  @override
  void dispose() {
    _uncount(_countedDiveId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(
      profileTrackingIndexProvider(widget.diveId),
      (_, index) => _forward(index),
    );
    return widget.child;
  }
}
