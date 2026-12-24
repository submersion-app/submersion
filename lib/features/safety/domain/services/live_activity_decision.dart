import 'package:equatable/equatable.dart';

import 'package:submersion/features/safety/domain/entities/surface_status.dart';

/// What iOS reports about the app's Live Activity.
enum LiveActivityPresence {
  none,
  active,

  /// Ended by iOS, and still on the Lock Screen for up to four hours.
  ended,
}

enum LiveActivityAction { nothing, start, update, end }

/// What the app remembers about its Live Activity, because iOS does not tell
/// a closed app why one went away. All times are true UTC instants.
class LiveActivityMemory extends Equatable {
  final DateTime? startedAt;

  /// The end of the dive the running one was last shown for, by the clock of
  /// its site, as is [dismissedDiveEnd].
  final DateTime? shownDiveEnd;

  /// The end of the dive whose activity the diver swiped away.
  final DateTime? dismissedDiveEnd;

  const LiveActivityMemory({
    this.startedAt,
    this.shownDiveEnd,
    this.dismissedDiveEnd,
  });

  @override
  List<Object?> get props => [startedAt, shownDiveEnd, dismissedDiveEnd];
}

typedef LiveActivityDecision = ({
  LiveActivityAction action,
  LiveActivityMemory memory,
});

/// iOS ends an activity this long after it started. One gone sooner was
/// swiped away.
const _systemLimit = Duration(hours: 8);

/// How much later than the dismissed dive the next one ends, at least. A
/// download can move a dive's end by a few minutes; that is the same dive.
const _sameDive = Duration(minutes: 10);

/// What to do with the Live Activity, and what to remember once it is done.
/// [enabled] is the app's own switch, [allowed] the one in iOS Settings.
LiveActivityDecision decideLiveActivity({
  required bool enabled,
  required bool allowed,
  required SurfaceStatus status,
  required LiveActivityPresence presence,
  required LiveActivityMemory memory,
  required DateTime now,
}) {
  // By the site's clock: the phone landing in another zone is no new dive.
  final diveEnd = status.lastDiveSiteEnd;
  final wanted = enabled && status.phaseAt(now) == SurfacePhase.noFly;
  if (!wanted || diveEnd == null) {
    if (presence == LiveActivityPresence.none) {
      return (action: LiveActivityAction.nothing, memory: memory);
    }
    return (
      action: LiveActivityAction.end,
      memory: LiveActivityMemory(dismissedDiveEnd: memory.dismissedDiveEnd),
    );
  }

  if (presence == LiveActivityPresence.active) {
    return (
      action: LiveActivityAction.update,
      memory: LiveActivityMemory(
        startedAt: memory.startedAt ?? now,
        shownDiveEnd: diveEnd,
      ),
    );
  }

  if (presence == LiveActivityPresence.none) {
    if (!allowed) {
      // Turning Live Activities off in iOS Settings removes the running one
      // as well. That is no swipe: forgotten here, it comes back once they
      // are on again.
      return (
        action: LiveActivityAction.nothing,
        memory: LiveActivityMemory(dismissedDiveEnd: memory.dismissedDiveEnd),
      );
    }
    final dismissed = _dismissedDive(memory, now);
    if (dismissed != null && !diveEnd.isAfter(dismissed.add(_sameDive))) {
      return (
        action: LiveActivityAction.nothing,
        memory: LiveActivityMemory(dismissedDiveEnd: dismissed),
      );
    }
  }

  return (
    action: LiveActivityAction.start,
    memory: LiveActivityMemory(startedAt: now, shownDiveEnd: diveEnd),
  );
}

/// The dive whose activity was swiped away, given that none is showing.
DateTime? _dismissedDive(LiveActivityMemory memory, DateTime now) {
  final startedAt = memory.startedAt;
  final swiped = startedAt != null && now.difference(startedAt) < _systemLimit;
  return swiped ? memory.shownDiveEnd : memory.dismissedDiveEnd;
}
