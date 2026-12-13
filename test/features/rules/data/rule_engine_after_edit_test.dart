import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';

import '../../../helpers/test_database.dart';
import '../rules_fixture.dart';

/// The after-edit trigger (#4411): a rule runs on a record a hand save made
/// newly match its condition, never on one it matched before the save.
void main() {
  late AppDatabase db;
  late RuleRepository rules;
  late RuleEngine engine;

  final gearDrysuit = ConditionNode(
    FieldPath(['gear', 'name']),
    QueryOp.eq,
    const StringValue('Drysuit'),
  );

  Future<List<String>> tagsOf(String diveId) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT tag_id FROM dive_tags WHERE dive_id = ? ORDER BY tag_id',
              variables: [Variable.withString(diveId)],
            )
            .get())
      r.read<String>('tag_id'),
  ];

  Future<int> runCount() async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM rule_runs').getSingle())
          .read<int>('n');

  Future<void> setDepth(String diveId, double metres) => db.customStatement(
    'UPDATE dives SET max_depth = ? WHERE id = ?',
    [metres, diveId],
  );

  setUp(() async {
    db = await setUpTestDatabase();
    await seedRuleDivers(db, ['me']);
    await seedRuleDive(db, 'd20', maxDepth: 20);
    await seedRuleDive(db, 'd35', maxDepth: 35);
    await db.customStatement(
      "INSERT INTO equipment (id, name, type, created_at, updated_at) "
      "VALUES ('dry', 'Drysuit', 'drysuit', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('cold', 'Cold', 0, 0)",
    );
    rules = RuleRepository();
    engine = RuleEngine(
      names: (_) async => NameIndex(const []),
      deviceLabel: () async => 'Test device',
    );
  });
  tearDown(tearDownTestDatabase);

  Future<String> rule(
    String name,
    QueryNode? condition,
    RuleAction action, {
    Set<RuleTrigger> triggers = const {RuleTrigger.afterEdit},
    RuleSubject subject = RuleSubject.dives,
  }) => rules.create(
    diverId: 'me',
    subject: subject,
    name: name,
    triggers: triggers,
    condition: condition,
    actions: [action],
  );

  const addDrysuit = DiveMembershipAction(
    DiveCollection.equipment,
    MembershipMode.add,
    ['dry'],
  );
  const tagCold = DiveMembershipAction(
    DiveCollection.tags,
    MembershipMode.add,
    ['cold'],
  );

  Future<Map<String, Set<String>>?> before(
    Set<String> ids, {
    RuleSubject subject = RuleSubject.dives,
    RuleEngine? using,
  }) => (using ?? engine).matchesBeforeEdit(
    diverId: 'me',
    subject: subject,
    ids: ids,
  );

  RuleRunRequest edited(
    Set<String> ids,
    Map<String, Set<String>>? matchedBefore, {
    RuleSubject subject = RuleSubject.dives,
  }) => RuleRunRequest(
    diverId: 'me',
    trigger: RuleRunTrigger.edited,
    targets: {subject: ids},
    matchedBefore: matchedBefore,
  );

  test('newly matching after an edit fires', () async {
    await rule('Cold when deep', depthOver(30), tagCold);
    final was = await before({'d20'});
    expect(was!.values.expand((s) => s), isEmpty);
    await setDepth('d20', 40);
    final r = await engine.run(edited({'d20'}, was));
    expect(await tagsOf('d20'), ['cold']);
    expect(r.runId, isNotNull);
  });

  test('matched before the save is left alone', () async {
    final id = await rule('Cold when deep', depthOver(30), tagCold);
    final was = await before({'d35'});
    expect(was![id], {'d35'});
    // The diver's save left the dive deep and without the tag.
    final r = await engine.run(edited({'d35'}, was));
    expect(await tagsOf('d35'), isEmpty);
    expect(r.changedAnything, isFalse);
  });

  test('an edit that leaves the match unchanged runs nothing', () async {
    await rule('Cold when deep', depthOver(30), tagCold);
    final was = await before({'d20'});
    final r = await engine.run(edited({'d20'}, was));
    expect(await tagsOf('d20'), isEmpty);
    expect(r.changedAnything, isFalse);
    expect(await runCount(), 0);
  });

  test('a rule with no condition never fires on an edit', () async {
    await rule('Cold always', null, tagCold);
    final was = await before({'d20'});
    final r = await engine.run(edited({'d20'}, was));
    expect(await tagsOf('d20'), isEmpty);
    expect(r.changedAnything, isFalse);
  });

  test('a rule chained by an earlier one fires', () async {
    await rule('Drysuit when deep', depthOver(30), addDrysuit);
    await rule('Cold when drysuit', gearDrysuit, tagCold);
    final was = await before({'d20'});
    await setDepth('d20', 40);
    final r = await engine.run(edited({'d20'}, was));
    expect(await tagsOf('d20'), ['cold']);
    expect(r.changedCountByRule.keys, contains('Cold when drysuit'));
  });

  test('only after-edit rules run on an edit', () async {
    final id = await rule(
      'Import only',
      depthOver(30),
      tagCold,
      triggers: {RuleTrigger.afterImport, RuleTrigger.afterManualCreate},
    );
    final was = await before({'d20'});
    expect(was, isNull);
    expect(id, isNotEmpty);
    await setDepth('d20', 40);
    await engine.run(edited({'d20'}, was));
    expect(await tagsOf('d20'), isEmpty);
  });

  test(
    'a rule missing from matchedBefore is judged with nothing removed',
    () async {
      await rule('Cold when deep', depthOver(30), tagCold);
      await engine.run(edited({'d35'}, const {}));
      expect(await tagsOf('d35'), ['cold']);
    },
  );

  test('planned dives never fire', () async {
    await seedRuleDive(db, 'p', planned: true, maxDepth: 20);
    await rule('Cold when deep', depthOver(30), tagCold);
    final was = await before({'p'});
    await setDepth('p', 40);
    final r = await engine.run(edited({'p'}, was));
    expect(await tagsOf('p'), isEmpty);
    expect(r.changedAnything, isFalse);
  });

  test('a planned dive saved as logged fires its edit rules', () async {
    // Planned dives never run rules, so logging one is when its edit rules
    // first see it: they fire, even with no condition (decided in #4411).
    await seedRuleDive(db, 'p', planned: true, maxDepth: 40);
    await rule('Cold always', null, tagCold);
    final was = await before({'p'});
    await db.customStatement("UPDATE dives SET is_planned = 0 WHERE id = 'p'");
    await engine.run(edited({'p'}, was));
    expect(await tagsOf('p'), ['cold']);
  });

  test('with no after-edit rule the before check reads no names', () async {
    await rule(
      'Import only',
      depthOver(30),
      tagCold,
      triggers: {RuleTrigger.afterImport},
    );
    var asked = 0;
    final quiet = RuleEngine(
      names: (_) async {
        asked++;
        return NameIndex(const []);
      },
      deviceLabel: () async => 'Test device',
    );
    // Null, not empty: nothing would run, so the save runs nothing after.
    expect(await before({'d20', 'd35'}, using: quiet), isNull);
    expect(asked, 0);
  });

  test('preview honours matchedBefore', () async {
    await rule('Cold when deep', depthOver(30), tagCold);
    final was = await before({'d35'});
    final r = await engine.preview(edited({'d35'}, was));
    expect(r.changedAnything, isFalse);
  });

  test('site rules: newly matching after an edit fires', () async {
    await seedRuleSite(db, 's1');
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, applies_to_sites) "
      "VALUES ('red', 'Red Sea', 0, 0, 1)",
    );
    await rule(
      'Red Sea',
      ConditionNode(
        FieldPath(['country']),
        QueryOp.eq,
        const StringValue('Egypt'),
      ),
      const SiteMembershipAction(SiteCollection.tags, MembershipMode.add, [
        'red',
      ]),
      subject: RuleSubject.sites,
    );
    final was = await before({'s1'}, subject: RuleSubject.sites);
    await db.customStatement(
      "UPDATE dive_sites SET country = 'Egypt' WHERE id = 's1'",
    );
    final r = await engine.run(edited({'s1'}, was, subject: RuleSubject.sites));
    expect(r.changedCountByRule, {'Red Sea': 1});
  });
}
