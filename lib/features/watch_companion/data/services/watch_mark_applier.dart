import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_computer/domain/services/fill_target_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_ledger.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';

/// What applying a watch mark did.
enum WatchMarkOutcome {
  /// Entered: a new draft, or a planned dive turned into one.
  createdDraft,

  /// Entered: the diver's draft that was open at that time, tapped on the
  /// phone as well.
  joinedDraft,

  /// Entered: a dive already in the logbook covers that time.
  filledLoggedDive,

  /// Surfaced: the mark's own draft, closed.
  closedDraft,

  /// Surfaced: the mark's own dive was already closed or logged.
  filledLoggedExit,

  /// The mark was applied before.
  duplicate,

  /// Surfaced: no dive to close.
  noTarget,
}

/// Places "Entered water" and "Surfaced" marks from the watch on the bound
/// diver's dives (issue #637).
///
/// Watch marks become dives only when the phone app next runs, which can be
/// hours or days after the dive and after the computer was downloaded on
/// another device. So a mark is placed by its own time, never by when it
/// arrives, and it acts only on the diver the watch is bound to. The
/// phone's own buttons are untouched: they still act on the newest dive
/// open on the device.
class WatchMarkApplier {
  WatchMarkApplier({
    required DiveDraftRepository drafts,
    required DiveRepository dives,
    required WatchMarkLedger ledger,
    required DiveMarkService marks,
  }) : _drafts = drafts,
       _dives = dives,
       _ledger = ledger,
       _marks = marks;

  final DiveDraftRepository _drafts;
  final DiveRepository _dives;
  final WatchMarkLedger _ledger;
  final DiveMarkService _marks;

  /// How far a watch tap and a dive's own times may disagree and still be
  /// the same dive: the allowance the fill matcher gives a dive computer's
  /// clock.
  static final Duration tolerance = const FillTargetMatcher().draftTolerance;

  /// How far back a dive that covers a mark can have started.
  static const _longestDive = Duration(hours: 12);

  /// Applies [mark] for [diverId]. Marks and the phone's own taps run one
  /// at a time, so two cannot both find nothing open and make two drafts.
  Future<WatchMarkOutcome> apply(WatchMark mark, {required String diverId}) =>
      _marks.inTurn(() async {
        if (_ledger.has(mark.id)) return WatchMarkOutcome.duplicate;
        final when = _wallClock(mark);
        return switch (mark.action) {
          WatchMarkAction.entered => _entered(mark, diverId, when),
          WatchMarkAction.surfaced => _surfaced(mark, diverId, when),
        };
      });

  /// The mark's time as a dive stores one: clock digits flagged UTC. The
  /// digits are those of the zone the tap was made in when the watch sent
  /// it, since the phone may read the mark days later somewhere else; from
  /// a watch that did not, the phone's own zone now.
  static DateTime _wallClock(WatchMark mark) {
    final offset = mark.utcOffset;
    return offset == null
        ? asWallClockUtc(mark.at.toLocal())
        : mark.at.toUtc().add(offset);
  }

  Future<WatchMarkOutcome> _entered(
    WatchMark mark,
    String diverId,
    DateTime when,
  ) async {
    final diverDrafts = await _drafts.getDrafts(diverId: diverId);

    // 1. Already in the logbook: the computer was downloaded first.
    final logged = await _loggedDiveCovering(diverId, when, diverDrafts);
    if (logged != null) {
      await _fillEntry(logged, mark.position);
      await _ledger.record(mark.id, logged);
      return WatchMarkOutcome.filledLoggedDive;
    }

    // 2. Open at that time: tapped on the phone as well.
    final open = _draftOpenAt(diverDrafts, when);
    if (open != null) {
      await _fillEntry(open.id, mark.position);
      await _ledger.record(mark.id, open.id);
      return WatchMarkOutcome.joinedDraft;
    }

    // 3. A new draft, by the path the phone's buttons take, so a planned
    // dive within two hours becomes it.
    final draft = await _drafts.createDraft(
      diverId: diverId,
      entryTime: when,
      entryLocation: mark.position,
    );
    await _ledger.record(mark.id, draft.id);
    return WatchMarkOutcome.createdDraft;
  }

  Future<WatchMarkOutcome> _surfaced(
    WatchMark mark,
    String diverId,
    DateTime when,
  ) async {
    // The dive its own entry made or joined, and no other.
    final enteredId = mark.enteredId;
    var diveId = enteredId == null ? null : _ledger.diveFor(enteredId);
    // With the ledger lost, the diver's draft that was open then.
    diveId ??= _draftOpenAt(
      await _drafts.getDrafts(diverId: diverId),
      when,
      openOnly: true,
    )?.id;
    final found = diveId == null ? null : await _dives.getDiveById(diveId);
    // A mark that names its diver writes only to that diver's dives,
    // whatever the ledger points at.
    final named = mark.diverId;
    final dive = found == null || (named != null && found.diverId != named)
        ? null
        : found;
    if (dive == null) {
      // Remembered, so the same mark is not tried on every launch.
      await _ledger.record(mark.id, null);
      return WatchMarkOutcome.noTarget;
    }

    final position = mark.position;
    if (dive.isDraft && dive.exitTime == null) {
      // Never before it began: the entry can be a phone tap made a few
      // minutes after the watch's, on a dive called off before then.
      final began = dive.entryTime ?? dive.dateTime;
      await _drafts.closeDraft(
        dive.id,
        exitTime: when.isBefore(began) ? began : when,
        exitLocation: position,
      );
      await _ledger.record(mark.id, dive.id);
      return WatchMarkOutcome.closedDraft;
    }
    // Closed or logged already: its times stand, and an empty position
    // fills, but only from a tap made about when the dive ended. A Surfaced
    // tapped long after is wherever the diver had got to by then.
    final ended =
        dive.exitTime ??
        dive.effectiveEntryTime.add(dive.effectiveRuntime ?? Duration.zero);
    final nearTheEnd = when.difference(ended).abs() <= tolerance;
    if (position != null && nearTheEnd) {
      await _dives.setDiveGps(
        dive.id,
        exitLatitude: position.latitude,
        exitLongitude: position.longitude,
      );
    }
    await _ledger.record(mark.id, dive.id);
    return WatchMarkOutcome.filledLoggedExit;
  }

  /// `setDiveGps` writes only an empty position, so a dive keeps one it has.
  Future<void> _fillEntry(String diveId, GeoPoint? position) async {
    if (position == null) return;
    await _dives.setDiveGps(
      diveId,
      entryLatitude: position.latitude,
      entryLongitude: position.longitude,
    );
  }

  /// The id of a dive of [diverId] that really happened and is not a draft,
  /// and that an entry tapped at [when] belongs to: from [tolerance] before
  /// its start, for a computer's clock, to its end. Not past its end: a tap
  /// after a dive is over is the next dive's, however short the surface
  /// interval. The nearest entry wins.
  Future<String?> _loggedDiveCovering(
    String diverId,
    DateTime when,
    List<Dive> diverDrafts,
  ) async {
    final draftIds = {for (final draft in diverDrafts) draft.id};
    final candidates = await _dives.getExecutedDiveTimesInRange(
      when.subtract(_longestDive),
      when.add(tolerance),
      diverId: diverId,
    );
    String? best;
    Duration? bestGap;
    for (final dive in candidates) {
      if (draftIds.contains(dive.id)) continue;
      final entry = dive.effectiveEntryTime;
      final exit = dive.effectiveExitTime;
      if (when.isBefore(entry.subtract(tolerance))) continue;
      if (when.isAfter(exit)) continue;
      final gap = when.difference(entry).abs();
      if (bestGap == null || gap < bestGap) {
        best = dive.id;
        bestGap = gap;
      }
    }
    return best;
  }

  /// The draft that was open at [when]: entered by then and not surfaced
  /// before it. The latest entry wins.
  ///
  /// For an entry, a draft entered within [tolerance] after [when] counts
  /// too: a phone tap a moment behind the watch's. For a surfacing
  /// ([openOnly]) it does not, since a dive cannot end before it begins,
  /// and only a draft still open is taken.
  Dive? _draftOpenAt(
    List<Dive> diverDrafts,
    DateTime when, {
    bool openOnly = false,
  }) {
    Dive? best;
    for (final draft in diverDrafts) {
      final entry = draft.entryTime ?? draft.dateTime;
      final latestEntry = openOnly ? when : when.add(tolerance);
      if (entry.isAfter(latestEntry)) continue;
      final exit = draft.exitTime;
      if (exit != null && (openOnly || !exit.isAfter(when))) continue;
      final bestEntry = best == null ? null : best.entryTime ?? best.dateTime;
      if (bestEntry == null || entry.isAfter(bestEntry)) best = draft;
    }
    return best;
  }
}
