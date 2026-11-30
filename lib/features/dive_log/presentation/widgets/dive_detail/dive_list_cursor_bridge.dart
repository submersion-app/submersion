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
class DiveListCursorBridge extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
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
    return child;
  }
}
