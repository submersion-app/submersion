import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_position.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';

/// Shares [diveId]'s profile cursor with the dive list's mini profile
/// (issue #5223).
///
/// The list scrubs in seconds ([listProfileCursorProvider]) over its own
/// downsampled series; the detail charts and cards follow a sample index
/// into [chartProfile] ([profileTrackingIndexProvider]). This sits on the
/// detail page, where [chartProfile] is known, and turns one into the other
/// both ways, as `PopOutCursorBridge` does for the pop-out. It sits above
/// the sections rather than beside the chart, so it keeps working while the
/// chart has scrolled away behind the pinned strip. Adds nothing to [child].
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
  @override
  void initState() {
    super.initState();
    // A row hovered and then clicked opens this page with the list already
    // on this dive; the listeners below hear only later changes.
    _applyListCursorAfterFrame();
  }

  @override
  void didUpdateWidget(DiveListCursorBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new series (another computer made active, or a source that has just
    // loaded) indexes differently: land the list's seconds on it again.
    if (!identical(oldWidget.chartProfile, widget.chartProfile)) {
      _applyListCursorAfterFrame();
    }
  }

  /// Moves this dive's cursor to the list's seconds, if the list is on this
  /// dive. After the frame: no provider may change mid-build.
  void _applyListCursorAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final seconds = listCursorSecondsFor(
        ref.read(listProfileCursorProvider),
        widget.diveId,
      );
      if (seconds != null) {
        setProfileCursorSeconds(
          ref,
          widget.diveId,
          widget.chartProfile,
          seconds,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final diveId = widget.diveId;
    final chartProfile = widget.chartProfile;
    ref.listen<ListProfileCursor?>(listProfileCursorProvider, (prev, next) {
      final seconds = listCursorSecondsFor(next, diveId);
      if (seconds == listCursorSecondsFor(prev, diveId)) return;
      setProfileCursorSeconds(ref, diveId, chartProfile, seconds);
    });
    ref.listen<int?>(profileTrackingIndexProvider(diveId), (_, index) {
      final cursor = ref.read(listProfileCursorProvider.notifier);
      final listSeconds = listCursorSecondsFor(cursor.state, diveId);
      if (index == null || index < 0 || index >= chartProfile.length) {
        // Clear only this dive's mark: the list may be scrubbing another.
        if (listSeconds != null) cursor.state = null;
        return;
      }
      // The list's seconds landed on this sample, which is rarely the exact
      // second scrubbed; echoing the sample's time back would jump its dot.
      if (listSeconds != null &&
          indexForTimestamp(chartProfile, listSeconds) == index) {
        return;
      }
      cursor.state = (diveId: diveId, seconds: chartProfile[index].timestamp);
    });
    return widget.child;
  }
}
