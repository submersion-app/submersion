import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';

/// Pure rules for running a pre-dive checklist session. No I/O; the
/// repository enforces persistence-level immutability, this class answers
/// "what may the diver do right now".
class ChecklistSessionEngine {
  const ChecklistSessionEngine._();

  /// Items must be passed sorted by [PreDiveSessionItem.sortOrder].
  static PreDiveSessionItem? nextActionableItem(
    PreDiveSession session,
    List<PreDiveSessionItem> sortedItems,
  ) {
    if (session.isLocked) return null;
    for (final item in sortedItems) {
      if (item.state == PreDiveItemState.pending) return item;
    }
    return null;
  }

  static bool isItemActionable(
    PreDiveSession session,
    List<PreDiveSessionItem> sortedItems,
    PreDiveSessionItem item,
  ) {
    if (session.isLocked) return false;
    if (item.state != PreDiveItemState.pending) return false;
    if (!session.strictOrder) return true;
    return nextActionableItem(session, sortedItems)?.id == item.id;
  }

  /// Required items must end Done or Flagged. Optional items never block.
  static bool canComplete(List<PreDiveSessionItem> items) {
    return items.every(
      (i) =>
          !i.isRequired ||
          i.state == PreDiveItemState.done ||
          i.state == PreDiveItemState.flagged,
    );
  }

  static int flaggedCount(List<PreDiveSessionItem> items) =>
      items.where((i) => i.state == PreDiveItemState.flagged).length;

  static int resolvedCount(List<PreDiveSessionItem> items) =>
      items.where((i) => i.isResolved).length;

  /// The step a pause re-check asks about (issue #6075): the resolved item
  /// with the latest tick, or null when there is none or when that item is
  /// not done. A skipped or flagged step claims no completion, so there is
  /// nothing to confirm. Equal ticks pick the later item in the list.
  static PreDiveSessionItem? recheckCandidate(List<PreDiveSessionItem> items) {
    PreDiveSessionItem? latest;
    for (final item in items) {
      final ticked = item.completedAt;
      if (!item.isResolved || ticked == null) continue;
      if (latest == null || !ticked.isBefore(latest.completedAt!)) {
        latest = item;
      }
    }
    return latest?.state == PreDiveItemState.done ? latest : null;
  }

  /// The instant a pause is measured from: the latest of the candidate's
  /// tick, its valid re-confirmation, and any step's found-not-done time.
  /// The last one lets a "No" settle the return; without it the step before
  /// the one just reset would be asked about on the very next tap.
  static DateTime? recheckReference(List<PreDiveSessionItem> items) {
    final candidate = recheckCandidate(items);
    if (candidate == null) return null;
    var reference = candidate.validReconfirmedAt ?? candidate.completedAt!;
    for (final item in items) {
      final failed = item.recheckFailedAt;
      if (failed != null && failed.isAfter(reference)) reference = failed;
    }
    return reference;
  }

  /// Whether the diver must confirm the last ticked step before going on.
  /// Only a strict-order run in progress asks. A null [pause] is Off.
  /// [settledAt] is a moment the diver was known to be at the run without a
  /// stored time to show for it; the pause is not measured from before it.
  static bool isRecheckDue({
    required PreDiveSession session,
    required List<PreDiveSessionItem> items,
    required Duration? pause,
    required DateTime now,
    DateTime? settledAt,
  }) {
    if (session.isLocked || !session.strictOrder || pause == null) {
      return false;
    }
    var reference = recheckReference(items);
    if (reference == null) return false;
    if (settledAt != null && settledAt.isAfter(reference)) {
      reference = settledAt;
    }
    return now.difference(reference) > pause;
  }
}
