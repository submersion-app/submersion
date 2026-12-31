import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_edit_save_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/run_rules_after_edit.dart';

/// What the after-dive debrief reads and writes (issue #6052): one dive,
/// one answer at a time, through the dive page's own save path.
class DebriefStore {
  DebriefStore(this._ref);

  static final _log = LoggerService.forClass(DebriefStore);

  final Ref _ref;

  /// The dive as stored now, or null when it is gone.
  Future<Dive?> read(String diveId) =>
      _ref.read(diveRepositoryProvider).getDiveById(diveId);

  /// Applies [apply] to the dive as stored now and writes the result as an
  /// edit of the card [cardId], so it shows in History like any other, and
  /// refreshes the dive list as the dive page does. False when [apply]
  /// changed nothing. Throws when the dive no longer exists.
  Future<bool> save(
    String diveId,
    Dive Function(Dive stored) apply,
    String cardId,
  ) async {
    final result = await _ref
        .read(diveEditSaveServiceProvider)
        .save(diveId: diveId, apply: apply, changedCardIds: {cardId});
    if (result == null) return false;
    // The write is committed. A refresh that fails from here on must not
    // read as a save that failed: the diver would be told the answer was
    // not saved, and its rules would not run.
    try {
      await _ref
          .read(paginatedDiveListProvider.notifier)
          .refreshAfterWrite(before: result.before, after: result.after);
    } catch (e, stackTrace) {
      _log.error(
        'Refresh after a debrief answer on dive $diveId failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
    return true;
  }
}

// no-tick: builds the DebriefStore SERVICE, not a query result.
final debriefStoreProvider = Provider<DebriefStore>(DebriefStore.new);

/// Takes the "after editing" rules' before check for one dive (issue
/// #4411) and returns what runs them. Called when a debrief opens; the
/// result is called once when it closes, if anything was saved.
typedef DebriefRulesCapture =
    Future<Future<void> Function()> Function(
      BuildContext context,
      WidgetRef ref,
      String diveId,
    );

/// The rules the dive page runs after a save, for the debrief to run once
/// for all its answers rather than once for each.
// no-tick: builds a function, not a query result.
final debriefRulesCaptureProvider = Provider<DebriefRulesCapture>((ref) {
  return (context, widgetRef, diveId) async {
    final rules = await captureRulesAfterEdit(
      context,
      widgetRef,
      subject: RuleSubject.dives,
      ids: {diveId},
    );
    return () async {
      final result = await rules.runAndReport();
      if (!(result?.changedAnything ?? false)) return;
      // The list holds the dive as the last answer left it, not what the
      // rules then wrote.
      final after = await ref.read(diveRepositoryProvider).getDiveById(diveId);
      if (after == null) return;
      await ref
          .read(paginatedDiveListProvider.notifier)
          .refreshAfterWrite(before: null, after: after, reloadRows: true);
    };
  };
});
