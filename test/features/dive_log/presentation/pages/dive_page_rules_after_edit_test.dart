import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/shared/widgets/markdown_notes/markdown_notes_field.dart';

import '../../../../helpers/test_database.dart';
import 'dive_detail_page_unlock_harness.dart';

/// Records the dive list's refreshes after a write, and its reloads.
class ReloadSpyList extends PaginatedDiveListNotifier {
  ReloadSpyList(super.repository, super.ref);

  /// Each refresh after a write, by whether it read the rows back.
  final refreshes = <bool>[];
  int reloads = 0;

  @override
  Future<void> refreshAfterWrite({
    required Dive? before,
    required Dive after,
    bool reloadRows = false,
  }) async => refreshes.add(reloadRows);

  @override
  Future<void> reloadLoadedPages() async => reloads++;
}

/// Stands in for the rule engine: records the before check and the edit
/// run, and when each came against the fake save's write count.
class SpyEngine extends RuleEngine {
  SpyEngine(this.save, {this.changes = false, this.fails = false})
    : super(names: (_) async => NameIndex(const []));

  /// Read lazily: the page's save service is made after the engine.
  FakeSave Function() save;
  final bool changes;

  /// Whether a run throws, as rules that fail do.
  final bool fails;
  int? savesAtBefore;
  int? savesAtRun;
  ({RuleSubject subject, Set<String> ids})? before;
  RuleRunRequest? ran;

  @override
  Future<Map<String, Set<String>>?> matchesBeforeEdit({
    required String diverId,
    required RuleSubject subject,
    required Set<String> ids,
  }) async {
    savesAtBefore = save().calls.length;
    before = (subject: subject, ids: ids);
    return {
      'r1': {...ids},
    };
  }

  @override
  Future<RuleRunResult> run(RuleRunRequest request) async {
    savesAtRun = save().calls.length;
    ran = request;
    if (fails) throw StateError('rules failed');
    if (!changes) return RuleRunResult.noRules;
    return const RuleRunResult(
      runId: 'run-1',
      changes: [
        RuleChange(
          subject: RuleSubject.dives,
          targetId: 'dive-1',
          ruleId: 'r1',
          ruleName: 'Wreck',
          field: 'diveTypes',
          before: <String>[],
          after: ['wreck'],
        ),
      ],
      changedTargetCount: 1,
      changedCountByRule: {'Wreck': 1},
      skippedRuleNames: [],
      skippedActionRuleNames: [],
      targetCount: 1,
      outOfScopeCount: 0,
    );
  }
}

void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<({SpyEngine engine, FakeSave save})> editNotesAndSave(
    WidgetTester tester, {
    bool changes = false,
    bool fails = false,
    Object? saveFails,
    void Function(ReloadSpyList list)? onList,
  }) async {
    late FakeSave save;
    final engine = SpyEngine(() => save, changes: changes, fails: fails);
    final page = await pumpPage(
      tester,
      extra: [
        ruleEngineProvider.overrideWithValue(engine),
        if (onList != null)
          paginatedDiveListProvider.overrideWith((ref) {
            final list = ReloadSpyList(ref.watch(diveRepositoryProvider), ref);
            onList(list);
            return list;
          }),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
      ],
    );
    save = page.save..failWith = saveFails;
    await unlock(tester);
    await openNotes(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(MarkdownNotesField),
        matching: find.byType(TextField),
      ),
      'Calm, then current',
    );
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    return (engine: engine, save: save);
  }

  testWidgets('a dive save checks before the write and runs after it', (
    tester,
  ) async {
    final r = await editNotesAndSave(tester);
    expect(r.save.calls, hasLength(1));
    expect(r.engine.before!.subject, RuleSubject.dives);
    expect(r.engine.before!.ids, {'dive-1'});
    expect(r.engine.savesAtBefore, 0);
    expect(r.engine.savesAtRun, 1);
    expect(r.engine.ran!.trigger, RuleRunTrigger.edited);
    expect(r.engine.ran!.targets, {
      RuleSubject.dives: {'dive-1'},
    });
    expect(r.engine.ran!.matchedBefore, {
      'r1': {'dive-1'},
    });
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('rules that changed the dive are named in a snackbar', (
    tester,
  ) async {
    await editNotesAndSave(tester, changes: true);
    expect(find.text('Rules changed this dive: Wreck'), findsOneWidget);
  });

  testWidgets('rules that changed the dive reload the list rows', (
    tester,
  ) async {
    ReloadSpyList? list;
    await editNotesAndSave(tester, changes: true, onList: (l) => list = l);
    // Once: the refresh reads the rows back instead of a second reload.
    expect(list!.refreshes, [true]);
    expect(list!.reloads, 0);
  });

  testWidgets('no rule change leaves the list rows alone', (tester) async {
    ReloadSpyList? list;
    await editNotesAndSave(tester, onList: (l) => list = l);
    expect(list!.refreshes, [false]);
    expect(list!.reloads, 0);
  });

  testWidgets('a save that fails runs no rules', (tester) async {
    final r = await editNotesAndSave(
      tester,
      saveFails: StateError('write failed'),
    );
    expect(r.engine.before, isNotNull);
    expect(r.engine.ran, isNull);
  });

  testWidgets('rules that fail leave the save standing', (tester) async {
    final r = await editNotesAndSave(tester, fails: true);
    expect(r.save.calls, hasLength(1));
    expect(find.text('Saved, but your rules could not run.'), findsOneWidget);
  });
}
