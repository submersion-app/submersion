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
  /// Kept from [initState]: [dispose] clears the mark after [ref] is gone.
  late final ProviderContainer _container;

  @override
  void initState() {
    super.initState();
    _container = ref.container;
    // The cursor outlives the page, so one reopened mid-scrub already has
    // an index the listener below will not hear. After the first frame: no
    // provider may change mid-build.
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
    // A page left mid-scrub (another dive opened, the page popped) may never
    // see its cursor cleared, and the row would keep the dot. A provider
    // cannot change while the tree is torn down, so clear after the frame.
    final container = _container;
    final diveId = widget.diveId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        final cursor = container.read(listProfileCursorProvider.notifier);
        if (cursor.state?.diveId == diveId) cursor.state = null;
      } on StateError {
        // The container went with the page (the app or a test tore the
        // scope down): there is no mark left to clear.
      }
    });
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
