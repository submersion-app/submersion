import 'package:submersion/core/providers/provider.dart';

/// A position on one dive's profile, in seconds on its timeline.
typedef ListProfileCursor = ({String diveId, int seconds});

/// Where the dive list's mini profile shows the profile cursor, and where
/// scrubbing one moves it to (issue #5223). Null when nothing is scrubbed.
///
/// Seconds, not the sample index [profileTrackingIndexProvider] holds: the
/// list draws a 120-sample summary merged across sources, whose indexes
/// never match the detail chart's series. The dive detail page bridges the
/// two (`DiveListCursorBridge`), as the pop-out bridge does for its window.
/// One value for the whole list, since only one pointer scrubs at a time.
final listProfileCursorProvider = StateProvider<ListProfileCursor?>(
  (ref) => null,
);

/// [cursor]'s seconds when it is on [diveId], else null.
int? listCursorSecondsFor(ListProfileCursor? cursor, String diveId) =>
    cursor != null && cursor.diveId == diveId ? cursor.seconds : null;
