import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/data/services/rule_undo_service.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/rules/presentation/run_rules_flow.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('RulesAfterEdit');

/// What one run of [RulesAfterEdit] did: its [result], or that it [failed].
class RulesAfterEditRun {
  const RulesAfterEditRun({this.result, this.failed = false});

  /// Null when nothing could run, or when the run failed.
  final RuleRunResult? result;

  /// Whether the run threw (logged): the save stands either way.
  final bool failed;
}

/// The "after editing" rules (#4411) for one hand save, held by the save
/// screen between its before check and its write. Made by
/// [captureRulesAfterEdit]; everything it needs was read while the page was
/// mounted, so it runs and reports even if the diver has left the page.
class RulesAfterEdit {
  RulesAfterEdit._({
    required AppLocalizations l10n,
    required ScaffoldMessengerState? messenger,
    required GoRouter? router,
    required RuleEngine? engine,
    required String? diverId,
    required this.subject,
    required Set<String> ids,
    required Map<String, Set<String>> matchedBefore,
    bool checkFailed = false,
  }) : _l10n = l10n,
       _messenger = messenger,
       _router = router,
       _engine = engine,
       _diverId = diverId,
       _ids = ids,
       _matchedBefore = matchedBefore,
       _checkFailed = checkFailed;

  final AppLocalizations _l10n;
  final ScaffoldMessengerState? _messenger;
  final GoRouter? _router;

  /// Null when the before check failed or found no rule to run: [run] then
  /// does nothing.
  final RuleEngine? _engine;
  final String? _diverId;
  final RuleSubject subject;
  final Set<String> _ids;
  final Map<String, Set<String>> _matchedBefore;

  /// Whether the before check threw (logged): no rule can run, and [run]
  /// says so once the write has committed, as a failed run does.
  final bool _checkFailed;

  /// Runs the edit rules on the saved records, leaving each rule's records
  /// that matched before the save alone. Null when nothing could run; a
  /// failure is thrown, for [run] to log and record.
  Future<RuleRunResult?> _runOrThrow() async {
    final engine = _engine;
    final diverId = _diverId;
    if (engine == null || diverId == null || _ids.isEmpty) return null;
    return engine.run(
      RuleRunRequest(
        diverId: diverId,
        trigger: RuleRunTrigger.edited,
        targets: {subject: _ids},
        matchedBefore: _matchedBefore,
      ),
    );
  }

  /// Runs the edit rules after the write has committed. A failure, of the
  /// run or of the before check, is logged and answered as
  /// [RulesAfterEditRun.failed], for the caller to say: the save stands
  /// either way.
  Future<RulesAfterEditRun> run() async {
    if (_checkFailed) return const RulesAfterEditRun(failed: true);
    try {
      return RulesAfterEditRun(result: await _runOrThrow());
    } catch (e, st) {
      _log.error('Rules could not run after an edit', error: e, stackTrace: st);
      return const RulesAfterEditRun(failed: true);
    }
  }

  /// [run], then tells the diver as the after-create run does: nothing when
  /// nothing changed (skipped rules are not reported after an edit, which
  /// is frequent), else the rules by name with Details opening the run, or
  /// that the save stands when the rules failed. Returns what [run] did, so
  /// the page can read the rules' writes back.
  Future<RuleRunResult?> runAndReport() async {
    final ran = await run();
    if (ran.failed) {
      _messenger?.showSnackBar(
        SnackBar(content: Text(_l10n.rules_create_failed)),
      );
      return null;
    }
    final result = ran.result;
    if (result == null || !result.changedAnything) return result;
    _messenger?.showSnackBar(
      ruleChangesSnackBar(
        _l10n,
        _router,
        result,
        subject: subject,
        single: true,
      ),
    );
    return result;
  }

  /// The line a bulk edit's own snackbar adds for [ran]: the rules that
  /// changed records, that the rules failed (the edit stands), or null when
  /// they changed nothing. An edit of one record reads "this dive" or
  /// "this site", as the save screens' own snackbars do.
  String? bulkLine(RulesAfterEditRun ran) {
    if (ran.failed) return _l10n.rules_create_failed;
    final result = ran.result;
    if (result == null || !result.changedAnything) return null;
    final rules = result.changedCountByRule.keys.join(', ');
    final single = _ids.length == 1;
    return switch (subject) {
      RuleSubject.dives when single => _l10n.rules_create_changedDive(rules),
      RuleSubject.dives => _l10n.rules_create_changedDives(rules),
      RuleSubject.sites when single => _l10n.rules_create_changedSite(rules),
      RuleSubject.sites => _l10n.rules_create_changedSites(rules),
    };
  }
}

/// Reads what the after-edit rules need from [context] and [ref] now, then
/// takes the before check on [ids] of [subject]: call it just before the
/// save writes, and run the result once the write has committed. Never
/// throws: a failed before check is logged and yields a [RulesAfterEdit]
/// that runs nothing and reports the failure once the save stands. A check
/// that finds no after-edit rule to run yields one that does nothing.
Future<RulesAfterEdit> captureRulesAfterEdit(
  BuildContext context,
  WidgetRef ref, {
  required RuleSubject subject,
  required Set<String> ids,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.maybeOf(context);
  final engine = ref.read(ruleEngineProvider);
  final diverIdFuture = ref.read(validatedCurrentDiverIdProvider.future);
  RulesAfterEdit inert({bool checkFailed = false}) => RulesAfterEdit._(
    l10n: l10n,
    messenger: messenger,
    router: router,
    engine: null,
    diverId: null,
    subject: subject,
    ids: const {},
    matchedBefore: const {},
    checkFailed: checkFailed,
  );
  try {
    final diverId = await diverIdFuture;
    if (diverId == null || ids.isEmpty) return inert();
    final matchedBefore = await engine.matchesBeforeEdit(
      diverId: diverId,
      subject: subject,
      ids: ids,
    );
    if (matchedBefore == null) return inert();
    return RulesAfterEdit._(
      l10n: l10n,
      messenger: messenger,
      router: router,
      engine: engine,
      diverId: diverId,
      subject: subject,
      ids: {...ids},
      matchedBefore: matchedBefore,
    );
  } catch (e, st) {
    _log.error(
      'Rules could not check before an edit',
      error: e,
      stackTrace: st,
    );
    return inert(checkFailed: true);
  }
}

/// A bulk edit's Undo once after-edit rules ran on it (#4411): the rule run
/// [runId] first, through [rules], then [undoEdit]. A bulk undo writes back
/// each record's whole earlier copy, which would also erase what the rules
/// wrote while the history still called that run undoable; undoing the run
/// first keeps the two in step. A rule undo that throws stops there and
/// rethrows, leaving the edit in place rather than half undone; so does one
/// that could take nothing back yet, as the run then stays undoable. With
/// no [runId] (the rules changed nothing) only the edit is undone.
Future<void> undoRulesThenEdit({
  required RuleUndoService rules,
  required String? runId,
  required Future<void> Function() undoEdit,
}) async {
  if (runId != null) {
    final undone = await rules.undo(runId);
    if (undone.nothingYet) {
      throw StateError('Rule run $runId could not be undone yet');
    }
  }
  await undoEdit();
}
