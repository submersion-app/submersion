import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'site_detail_page_unlock_harness.dart';

/// Records each run of the rules, and the after-edit before checks.
class _RecordingRules extends Fake implements RuleEngine {
  _RecordingRules({this.result});

  /// What a run answers; null throws, as rules that fail do.
  final RuleRunResult? result;
  final requests = <RuleRunRequest>[];
  final befores = <Set<String>>[];

  @override
  Future<Map<String, Set<String>>?> matchesBeforeEdit({
    required String diverId,
    required RuleSubject subject,
    required Set<String> ids,
  }) async {
    befores.add(ids);
    return const {};
  }

  @override
  Future<RuleRunResult> run(RuleRunRequest request) async {
    requests.add(request);
    return result ?? (throw StateError('no rules here'));
  }
}

/// Saving a stored site from its page runs the diver's after-edit rules
/// (#4411): checked before the write, run after it, and said.
void main() {
  final l = AppLocalizationsEn();

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
  }

  Future<void> openNotes(WidgetTester tester) async {
    await tester.ensureVisible(find.text(l.diveSites_detail_section_notes));
    await tester.tap(find.text(l.diveSites_detail_section_notes));
    await tester.pumpAndSettle();
  }

  Future<void> typeNotes(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextFormField).last, text);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  // A site's after-create rules run once, when it is created (#3513);
  // saving a stored site runs only its after-edit rules (#4411), checked
  // before the write and run after it.
  testWidgets('saving a stored site runs only the after-edit rules', (
    tester,
  ) async {
    final rules = _RecordingRules(result: RuleRunResult.noRules);
    final page = await pumpSitePage(
      tester,
      extra: [ruleEngineProvider.overrideWithValue(rules)],
    );
    await unlock(tester);
    await openNotes(tester);
    await typeNotes(tester, 'Choppy');

    await save(tester);

    expect(page.save.calls, hasLength(1));
    expect(rules.befores, [
      {'s1'},
    ]);
    final run = rules.requests.single;
    expect(run.trigger, RuleRunTrigger.edited);
    expect(run.targets, {
      RuleSubject.sites: {'s1'},
    });
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a site save that fails runs no rules (#4411)', (tester) async {
    final rules = _RecordingRules(result: RuleRunResult.noRules);
    final page = await pumpSitePage(
      tester,
      extra: [ruleEngineProvider.overrideWithValue(rules)],
    );
    page.save.failWith = StateError('the save failed');
    await unlock(tester);
    await openNotes(tester);
    await typeNotes(tester, 'Choppy');

    await save(tester);

    expect(rules.befores, hasLength(1));
    expect(rules.requests, isEmpty);
  });

  testWidgets('rules that fail leave the site save standing (#4411)', (
    tester,
  ) async {
    // A null result makes the recording engine throw, as failing rules do.
    final rules = _RecordingRules();
    final page = await pumpSitePage(
      tester,
      extra: [ruleEngineProvider.overrideWithValue(rules)],
    );
    await unlock(tester);
    await openNotes(tester);
    await typeNotes(tester, 'Choppy');

    await save(tester);

    expect(page.save.calls, hasLength(1));
    expect(find.text('Saved, but your rules could not run.'), findsOneWidget);
  });

  testWidgets('rules that changed a saved site are named (#4411)', (
    tester,
  ) async {
    final rules = _RecordingRules(
      result: const RuleRunResult(
        runId: 'run-1',
        changes: [
          RuleChange(
            subject: RuleSubject.sites,
            targetId: 's1',
            ruleId: 'r1',
            ruleName: 'Red Sea',
            field: 'tags',
            before: <String>[],
            after: ['red'],
          ),
        ],
        changedTargetCount: 1,
        changedCountByRule: {'Red Sea': 1},
        skippedRuleNames: [],
        skippedActionRuleNames: [],
        targetCount: 1,
        outOfScopeCount: 0,
      ),
    );
    await pumpSitePage(
      tester,
      extra: [ruleEngineProvider.overrideWithValue(rules)],
    );
    await unlock(tester);
    await openNotes(tester);
    await typeNotes(tester, 'Choppy');

    await save(tester);

    expect(find.text('Rules changed this site: Red Sea'), findsOneWidget);
  });
}
