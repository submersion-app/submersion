import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/data/services/rule_undo_service.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/rules/presentation/run_rules_after_edit.dart';

import '../../../helpers/test_database.dart';
import '../rules_fixture.dart';
import 'rules_test_app.dart';

/// The save screens' after-edit helper (#4411): the before check, the run
/// after the write, and what the diver is told.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await seedRuleDivers(db, ['me']);
    await seedRuleDive(db, 'd20', maxDepth: 20);
    await seedRuleDive(db, 'd35', maxDepth: 35);
  });
  tearDown(tearDownTestDatabase);

  Future<void> rule({
    Set<RuleTrigger> triggers = const {RuleTrigger.afterEdit},
    RuleAction action = kAddDeepType,
  }) => RuleRepository().create(
    diverId: 'me',
    subject: RuleSubject.dives,
    name: 'Deep',
    triggers: triggers,
    condition: depthOver(30),
    actions: [action],
  );

  /// Pumps a host whose "save" button takes the before check, runs
  /// [write], then [after] with the captured helper.
  Future<List<String>> pumpAndSave(
    WidgetTester tester, {
    required String diveId,
    Set<String>? ids,
    Future<void> Function()? write,
    Future<void> Function(RulesAfterEdit rules)? after,
    List<dynamic> extra = const [],
  }) async {
    final pushed = await tester.runAsync(
      () => pumpRulesApp(
        tester,
        extra: extra,
        path: '/host',
        home: (_) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  final rules = await captureRulesAfterEdit(
                    context,
                    ref,
                    subject: RuleSubject.dives,
                    ids: ids ?? {diveId},
                  );
                  await write?.call();
                  await (after ?? (r) => r.runAndReport())(rules);
                },
                child: const Text('save'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await settleRuleWork(tester);
    return pushed!;
  }

  Future<void> deepen() =>
      db.customStatement("UPDATE dives SET max_depth = 40 WHERE id = 'd20'");

  testWidgets(
    'newly matching dive is changed and the snackbar names the rule',
    (tester) async {
      await tester.runAsync(() => rule());
      final pushed = await pumpAndSave(tester, diveId: 'd20', write: deepen);
      expect(
        await tester.runAsync(() => ruleDiveTypes(db, 'd20')),
        contains('deep'),
      );
      expect(find.text('Rules changed this dive: Deep'), findsOneWidget);
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(pushed.single, startsWith('/rules/history/'));
    },
  );

  testWidgets('no change is silent', (tester) async {
    await tester.runAsync(() => rule());
    await pumpAndSave(tester, diveId: 'd35');
    expect(await tester.runAsync(() => ruleDiveTypes(db, 'd35')), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a skipped rule is not reported', (tester) async {
    await tester.runAsync(
      () => rule(
        action: const DiveMembershipAction(
          DiveCollection.tags,
          MembershipMode.add,
          ['deleted'],
        ),
      ),
    );
    await pumpAndSave(tester, diveId: 'd20', write: deepen);
    expect(find.byType(SnackBar), findsNothing);
  });

  // Review fix: a check that failed means the rules could not run, which is
  // said once the save stands, as a failed run is.
  testWidgets('a failing before check leaves the save alone and says so', (
    tester,
  ) async {
    await tester.runAsync(() => rule());
    RulesAfterEditRun? ran;
    var wrote = false;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: () async {
        wrote = true;
        await deepen();
      },
      after: (r) async => ran = await r.run(),
      extra: [
        ruleEngineProvider.overrideWithValue(
          RuleEngine(names: (_) => throw StateError('names failed')),
        ),
      ],
    );
    expect(wrote, isTrue);
    // Nothing ran, and the run reads as failed for the page to say.
    expect(ran!.result, isNull);
    expect(ran!.failed, isTrue);
    expect(await tester.runAsync(() => ruleDiveTypes(db, 'd20')), isEmpty);
  });

  testWidgets('a failing before check is reported after the save', (
    tester,
  ) async {
    await tester.runAsync(() => rule());
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: deepen,
      extra: [
        ruleEngineProvider.overrideWithValue(
          RuleEngine(names: (_) => throw StateError('names failed')),
        ),
      ],
    );
    expect(find.text('Saved, but your rules could not run.'), findsOneWidget);
  });

  testWidgets('a failing run reports the failure', (tester) async {
    await tester.runAsync(() => rule());
    var calls = 0;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: deepen,
      extra: [
        ruleEngineProvider.overrideWithValue(
          RuleEngine(
            names: (_) async {
              // The before check resolves names once; the run fails.
              if (++calls > 1) throw StateError('names failed');
              return NameIndex(const []);
            },
            deviceLabel: () async => 'Test device',
          ),
        ),
      ],
    );
    expect(find.text('Saved, but your rules could not run.'), findsOneWidget);
  });

  testWidgets('bulkLine names the rules that changed records', (tester) async {
    await tester.runAsync(() => rule());
    String? line;
    String? quiet;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: deepen,
      after: (r) async {
        line = r.bulkLine(await r.run());
        quiet = r.bulkLine(
          const RulesAfterEditRun(result: RuleRunResult.noRules),
        );
      },
    );
    // Review fix: an edit of one dive reads "this dive".
    expect(line, 'Rules changed this dive: Deep');
    expect(quiet, isNull);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('bulkLine reads "these dives" for an edit of several', (
    tester,
  ) async {
    await tester.runAsync(() => rule());
    String? line;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      ids: {'d20', 'd35'},
      write: deepen,
      after: (r) async => line = r.bulkLine(await r.run()),
    );
    expect(line, 'Rules changed these dives: Deep');
  });

  testWidgets('bulkLine reports a run that failed', (tester) async {
    await tester.runAsync(() => rule());
    var calls = 0;
    String? line;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: deepen,
      after: (r) async => line = r.bulkLine(await r.run()),
      extra: [
        ruleEngineProvider.overrideWithValue(
          RuleEngine(
            names: (_) async {
              if (++calls > 1) throw StateError('names failed');
              return NameIndex(const []);
            },
            deviceLabel: () async => 'Test device',
          ),
        ),
      ],
    );
    expect(line, 'Saved, but your rules could not run.');
  });

  // Review fix: the line follows the run it is handed, not whichever run
  // the helper made last.
  testWidgets('bulkLine judges the run it is given', (tester) async {
    await tester.runAsync(() => rule());
    var calls = 0;
    RulesAfterEditRun? failed;
    String? other;
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: deepen,
      after: (r) async {
        failed = await r.run();
        other = r.bulkLine(const RulesAfterEditRun());
      },
      extra: [
        ruleEngineProvider.overrideWithValue(
          RuleEngine(
            names: (_) async {
              if (++calls > 1) throw StateError('names failed');
              return NameIndex(const []);
            },
            deviceLabel: () async => 'Test device',
          ),
        ),
      ],
    );
    expect(failed!.failed, isTrue);
    expect(failed!.result, isNull);
    expect(other, isNull);
  });

  testWidgets('a rule made between the check and the run does not fire', (
    tester,
  ) async {
    // No after-edit rule at the check: the save runs nothing after it.
    await pumpAndSave(
      tester,
      diveId: 'd20',
      write: () async {
        await rule();
        await deepen();
      },
    );
    expect(await tester.runAsync(() => ruleDiveTypes(db, 'd20')), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  group('undoRulesThenEdit', () {
    test('undoes the rule run first, then the edit', () async {
      final order = <String>[];
      await undoRulesThenEdit(
        rules: _SpyUndo(order),
        runId: 'run-1',
        undoEdit: () async => order.add('edit'),
      );
      expect(order, ['rules:run-1', 'edit']);
    });

    test('a failing rule undo leaves the edit', () async {
      final order = <String>[];
      await expectLater(
        undoRulesThenEdit(
          rules: _SpyUndo(order, fail: true),
          runId: 'run-1',
          undoEdit: () async => order.add('edit'),
        ),
        throwsStateError,
      );
      expect(order, ['rules:run-1']);
    });

    // Review fix: a run the rule undo could not take back yet is still
    // listed as undoable, so the edit's undo must not erase its writes.
    test('a rule undo that restores nothing yet leaves the edit', () async {
      final order = <String>[];
      await expectLater(
        undoRulesThenEdit(
          rules: _SpyUndo(
            order,
            answer: const RuleUndoResult(nothingYet: true),
          ),
          runId: 'run-1',
          undoEdit: () async => order.add('edit'),
        ),
        throwsStateError,
      );
      expect(order, ['rules:run-1']);
    });

    test('a run already undone still undoes the edit', () async {
      final order = <String>[];
      await undoRulesThenEdit(
        rules: _SpyUndo(
          order,
          answer: const RuleUndoResult(alreadyUndone: true),
        ),
        runId: 'run-1',
        undoEdit: () async => order.add('edit'),
      );
      expect(order, ['rules:run-1', 'edit']);
    });

    test('with no run it undoes only the edit', () async {
      final order = <String>[];
      await undoRulesThenEdit(
        rules: _SpyUndo(order),
        runId: null,
        undoEdit: () async => order.add('edit'),
      );
      expect(order, ['edit']);
    });
  });
}

/// Records each run undone and answers [answer], or fails.
class _SpyUndo extends RuleUndoService {
  _SpyUndo(
    this.order, {
    this.fail = false,
    this.answer = const RuleUndoResult(restoredTargets: 1),
  });

  final List<String> order;
  final bool fail;
  final RuleUndoResult answer;

  @override
  Future<RuleUndoResult> undo(String runId) async {
    order.add('rules:$runId');
    if (fail) throw StateError('undo failed');
    return answer;
  }
}
