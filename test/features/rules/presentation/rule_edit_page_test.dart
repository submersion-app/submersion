import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';
import 'package:submersion/features/insights/presentation/providers/dive_deco_status_providers.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/rules/domain/entities/rule.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/pages/rule_edit_page.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_action.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../rules_fixture.dart';
import 'rules_test_app.dart';

void main() {
  late AppDatabase db;
  late RuleRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    await seedRuleDivers(db, ['me']);
    repo = RuleRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<List<Rule>> saved([RuleSubject s = RuleSubject.dives]) async =>
      repo.getAll(subject: s, diverId: 'me', names: kRuleTestNames);

  Future<void> pumpEditor(
    WidgetTester tester, {
    String? ruleId,
    MockSettingsNotifier? settings,
    NameIndex? names,
    List<dynamic> extra = const [],
  }) async {
    await tester.runAsync(
      () => pumpRulesApp(
        tester,
        path: '/rules/edit',
        home: (_) => RuleEditPage(ruleId: ruleId),
        settings: settings,
        names: names == null ? null : (_) async => names,
        extra: extra,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> addAction(WidgetTester tester, String entry) async {
    await tester.ensureVisible(find.byKey(const ValueKey('rule_add_action')));
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    // The list is long and built lazily; search the way a diver would.
    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      entry,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    // The bar's Save enables on the frame after the edit.
    await tester.pump();
    await tester.tap(find.widgetWithText(RecordEditAction, 'Save'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a new dive rule saves its name and a type action', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('rule_name')),
      'Deep dives',
    );
    await addAction(tester, 'Add dive types');
    await tester.tap(find.text('Deep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Add dive types: Deep'), findsOneWidget);
    await save(tester);
    final rules = await tester.runAsync(saved);
    expect(rules!.single.name, 'Deep dives');
    expect(rules.single.triggers, {RuleTrigger.afterImport});
    expect(rules.single.actions, const [
      DiveMembershipAction(DiveCollection.diveTypes, MembershipMode.add, [
        'deep',
      ]),
    ]);
  });

  testWidgets('an imperial diver sets swell height in feet', (tester) async {
    await pumpEditor(
      tester,
      settings: MockSettingsNotifier(
        const AppSettings(depthUnit: DepthUnit.feet),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('rule_name')), 'Swell');
    await addAction(tester, 'Swell height');
    await tester.enterText(
      find.byKey(const ValueKey('rule_value_number')),
      '3',
    );
    // NumberField reports its value a frame after the edit.
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rule_action_ok')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3'), findsWidgets);
    expect(find.textContaining('ft'), findsWidgets);
    await save(tester);
    final action =
        (await tester.runAsync(saved))!.single.actions.single
            as SetDiveFieldAction;
    expect(action.field, BulkField.swellHeight);
    expect(action.values['swellHeight'] as double, closeTo(0.9144, 1e-6));
  });

  testWidgets('the role choice leaves out roles the diver hid', (tester) async {
    // As every other role picker does (#401).
    await pumpEditor(
      tester,
      settings: MockSettingsNotifier(
        const AppSettings(
          hiddenBuiltInIds: {
            'diveRoles': {'instructor'},
          },
        ),
      ),
      names: NameIndex.fromRefs({
        QuerySubject.diveTypes: const [],
        QuerySubject.tags: const [],
        QuerySubject.sites: const [],
        QuerySubject.buddies: const [RefValue('ann', 'Ann')],
        QuerySubject.equipment: const [],
      }),
    );
    await addAction(tester, 'Add buddies');
    await tester.tap(find.text('Ann'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Role'), findsOneWidget);
    expect(find.text('Buddy'), findsOneWidget);
    expect(find.text('Instructor'), findsNothing);
  });

  testWidgets('the append dialog edits Markdown', (tester) async {
    await pumpEditor(tester);
    await addAction(tester, 'Append to notes');
    expect(find.byTooltip('Bold'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('text typed into the append dialog survives a rebuild', (
    tester,
  ) async {
    // A router refresh rebuilds every open route's page; a controller made
    // in the dialog's builder came back with the starting text.
    await pumpEditor(tester);
    await addAction(tester, 'Append to notes');
    await tester.enterText(
      find.byKey(const ValueKey('rule_value_append')),
      'Boat dive',
    );
    await tester.pump();
    GoRouter.of(tester.element(find.byType(RuleEditPage))).refresh();
    await tester.pumpAndSettle();
    expect(find.text('Boat dive'), findsOneWidget);
  });

  testWidgets('Save stays disabled with no actions', (tester) async {
    await pumpEditor(tester);
    await tester.enterText(find.byKey(const ValueKey('rule_name')), 'Empty');
    await tester.pump();
    final button = tester.widget<RecordEditAction>(
      find.widgetWithText(RecordEditAction, 'Save'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('editing keeps the id and the subject', (tester) async {
    late String id;
    await tester.runAsync(() async {
      id = await repo.create(
        diverId: 'me',
        subject: RuleSubject.sites,
        name: 'Red Sea',
        triggers: const {RuleTrigger.afterImport},
        condition: null,
        actions: const [AppendSiteDescriptionAction('Warm')],
      );
    });
    await pumpEditor(tester, ruleId: id);
    expect(find.byKey(const ValueKey('rule_subject_picker')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('rule_name')),
      'Red Sea 2',
    );
    await save(tester);
    final rules = await tester.runAsync(() => saved(RuleSubject.sites));
    expect(rules!.single.id, id);
    expect(rules.single.name, 'Red Sea 2');
    expect(rules.single.subject, RuleSubject.sites);
  });

  testWidgets('the action picker filters by search', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      'swell',
    );
    await tester.pumpAndSettle();
    expect(find.text('Swell height'), findsOneWidget);
    expect(find.text('Water type'), findsNothing);
    expect(find.text('Water and conditions'), findsOneWidget);
    expect(find.text('Weather'), findsNothing);
  });

  testWidgets('the action picker shows its groups under headings', (
    tester,
  ) async {
    // #5997: headings in display order, field entries without the verb.
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();

    expect(find.text('Lists'), findsOneWidget);
    expect(find.text('Add dive types'), findsOneWidget);
    expect(find.text('Set rating'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Lists')).dy,
      lessThan(tester.getTopLeft(find.text('Add dive types')).dy),
    );
  });

  testWidgets('a group name in the search shows the whole group', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      'rebreather',
    );
    await tester.pumpAndSettle();

    expect(find.text('Dive mode and rebreather'), findsOneWidget);
    for (final entry in ['Dive mode', 'Low setpoint', 'Scrubber duration']) {
      expect(find.text(entry), findsOneWidget, reason: entry);
    }
    expect(find.text('Lists'), findsNothing);
  });

  testWidgets('a search without a match says so', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      'zzzz',
    );
    await tester.pumpAndSettle();

    expect(find.text('No action matches'), findsOneWidget);
  });

  testWidgets('a search after scrolling starts at the group heading', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    addTearDown(tester.view.reset);
    // A phone with its keyboard open: the group is taller than the list.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    final list = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(ListView),
    );
    await tester.drag(list, const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(find.text('Append to notes'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      'water',
    );
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.pixels, 0);
    expect(find.text('Water and conditions'), findsOneWidget);
    expect(find.text('Water type'), findsOneWidget);
  });

  testWidgets('the no-match line fits above a landscape keyboard', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('rule_add_action')));
    await tester.pumpAndSettle();
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(800, 360);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.enterText(
      find.byKey(const ValueKey('rule_action_search')),
      'zzzz',
    );
    await tester.pumpAndSettle();

    // Too little height shows up as a layout overflow.
    expect(tester.takeException(), isNull);
    expect(find.text('No action matches'), findsOneWidget);
  });

  testWidgets('a picked field opens its editor under the full wording', (
    tester,
  ) async {
    await pumpEditor(tester);
    await addAction(tester, 'Dive mode');

    expect(find.text('Set dive mode'), findsOneWidget);
  });

  testWidgets('a rule from a newer version opens read-only', (tester) async {
    late String id;
    await tester.runAsync(() async {
      id = await repo.create(
        diverId: 'me',
        subject: RuleSubject.dives,
        name: 'Future',
        triggers: const {RuleTrigger.afterImport},
        condition: null,
        actions: const [AppendDiveNotesAction('x')],
      );
      await db.customStatement(
        "UPDATE rules SET actions_json = '{\"version\":9,\"actions\":[]}' "
        "WHERE id = '$id'",
      );
    });
    await pumpEditor(tester, ruleId: id);
    expect(find.textContaining('Made by a newer version'), findsOneWidget);
    expect(find.widgetWithText(RecordEditAction, 'Save'), findsNothing);
  });

  testWidgets('Save waits while the condition text does not parse', (
    tester,
  ) async {
    // The text field keeps the last tree that parsed; saving then would
    // store a condition other than the one on screen.
    late String id;
    await tester.runAsync(() async {
      id = await repo.create(
        diverId: 'me',
        subject: RuleSubject.dives,
        name: 'Deep',
        triggers: const {RuleTrigger.afterImport},
        condition: depthOver(30) as QueryNode,
        actions: const [AppendDiveNotesAction('deep')],
      );
    });
    await pumpEditor(tester, ruleId: id);
    final field = find.descendant(
      of: find.byKey(const ValueKey('rule_condition_dives')),
      matching: find.byType(TextField),
    );
    RecordEditAction save() =>
        tester.widget(find.widgetWithText(RecordEditAction, 'Save'));

    await tester.enterText(field, 'depth > 30 and site = "Nowhere"');
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);

    await tester.enterText(field, 'depth > 40');
    await tester.pumpAndSettle();
    expect(save().onPressed, isNotNull);
  });

  group('while a deco count waits on the dive analysis (#4461)', () {
    // A count over deco waits for the analysis, which on a library nothing
    // has analyzed runs for minutes: the editor says how far it has got.
    Future<void> pumpWaiting(WidgetTester tester, QueryNode condition) async {
      late String id;
      await tester.runAsync(() async {
        id = await repo.create(
          diverId: 'me',
          subject: RuleSubject.dives,
          name: 'Rule',
          triggers: const {RuleTrigger.afterImport},
          condition: condition,
          actions: const [AppendDiveNotesAction('x')],
        );
      });
      await pumpEditor(
        tester,
        ruleId: id,
        extra: [
          ruleMatchCountProvider.overrideWith(
            (ref, key) => Completer<int?>().future,
          ),
          diveDecoStatusProgressProvider.overrideWith(
            (ref) => (analyzed: 3, total: 10),
          ),
        ],
      );
    }

    testWidgets('a deco condition shows the progress', (tester) async {
      await pumpWaiting(
        tester,
        ConditionNode(FieldPath(['deco']), QueryOp.eq, const BoolValue(true)),
      );
      expect(find.text('Analyzing dives: 3 of 10'), findsOneWidget);
    });

    testWidgets('a condition that does not read deco does not', (tester) async {
      await pumpWaiting(tester, depthOver(30) as QueryNode);
      expect(find.text('Analyzing dives: 3 of 10'), findsNothing);
    });
  });

  testWidgets('switching subject clears a half-typed condition\'s block', (
    tester,
  ) async {
    // The new subject's condition editor starts empty: nothing on screen
    // is wrong, so nothing may hold Save back.
    await pumpEditor(tester);
    await tester.enterText(find.byKey(const ValueKey('rule_name')), 'Walls');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('rule_condition_dives')),
        matching: find.byType(TextField),
      ),
      'depth >',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sites'));
    await tester.pumpAndSettle();
    await addAction(tester, 'Append to description');
    await tester.enterText(
      find.byKey(const ValueKey('rule_value_append')),
      'Wall dive',
    );
    await tester.tap(find.byKey(const ValueKey('rule_action_ok')));
    await tester.pumpAndSettle();
    final save = tester.widget<RecordEditAction>(
      find.widgetWithText(RecordEditAction, 'Save'),
    );
    expect(save.onPressed, isNotNull);
  });

  testWidgets('the condition shows a live match count', (tester) async {
    await tester.runAsync(() async {
      await seedRuleDive(db, 'd1', maxDepth: 25);
      await seedRuleDive(db, 'd2', maxDepth: 40);
      await repo.create(
        diverId: 'me',
        subject: RuleSubject.dives,
        name: 'Deep',
        triggers: const {RuleTrigger.afterImport},
        condition: depthOver(30) as QueryNode,
        actions: const [AppendDiveNotesAction('deep')],
      );
    });
    final id = (await tester.runAsync(saved))!.single.id;
    await pumpEditor(tester, ruleId: id);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Matches 1 of your dives'), findsOneWidget);
  });

  testWidgets('renaming a rule whose condition no longer loads keeps it', (
    tester,
  ) async {
    const stored =
        '{"version":1,"node":{"t":"cond","path":["noSuchField"],'
        '"op":"eq","value":{"k":"str","v":"x"}}}';
    late String id;
    await tester.runAsync(() async {
      id = await repo.create(
        diverId: 'me',
        subject: RuleSubject.dives,
        name: 'Broken',
        triggers: const {RuleTrigger.afterImport},
        condition: null,
        actions: const [AppendDiveNotesAction('x')],
      );
      await db.customStatement(
        "UPDATE rules SET condition_json = '$stored' WHERE id = '$id'",
      );
    });
    await pumpEditor(tester, ruleId: id);
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(find.textContaining('matches every dive'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('rule_name')), 'Renamed');
    await save(tester);
    final row = await tester.runAsync(
      () => db
          .customSelect(
            "SELECT name, condition_json FROM rules WHERE id = '$id'",
          )
          .getSingle(),
    );
    expect(row!.read<String>('name'), 'Renamed');
    expect(row.read<String>('condition_json'), stored);
  });

  testWidgets('the edit trigger box stores and reloads (#4411)', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.enterText(find.byKey(const ValueKey('rule_name')), 'Wreck');
    await tester.ensureVisible(find.text('After editing a dive'));
    await tester.tap(find.text('After editing a dive'));
    await tester.pumpAndSettle();
    await addAction(tester, 'Add dive types');
    await tester.tap(find.text('Deep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await save(tester);
    final rules = await tester.runAsync(saved);
    expect(rules!.single.triggers, {
      RuleTrigger.afterImport,
      RuleTrigger.afterEdit,
    });
    await pumpEditor(tester, ruleId: rules.single.id);
    final box = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'After editing a dive'),
    );
    expect(box.value, isTrue);
  });

  testWidgets('a new site rule offers After editing a site (#4411)', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Sites'));
    await tester.pumpAndSettle();
    expect(find.text('After editing a site'), findsOneWidget);
    expect(find.text('After editing a dive'), findsNothing);
  });

  testWidgets(
    'the no-condition note shows only with the edit trigger (#4411)',
    (tester) async {
      const note =
          'On an edit, a rule runs only when the save makes its condition '
          'true, or when a planned dive is logged. Add a condition for it to '
          'run after other edits.';
      await pumpEditor(tester);
      expect(find.text(note), findsNothing);
      await tester.ensureVisible(find.text('After editing a dive'));
      await tester.tap(find.text('After editing a dive'));
      await tester.pumpAndSettle();
      expect(find.text(note), findsOneWidget);
      final field = find.descendant(
        of: find.byKey(const ValueKey('rule_condition_dives')),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'depth > 30');
      await tester.pumpAndSettle();
      expect(find.text(note), findsNothing);
    },
  );

  // Review fix: a condition that no longer loads is still a condition, so
  // the note asking for one stays away.
  testWidgets('no note for an edit rule whose condition will not load', (
    tester,
  ) async {
    const stored =
        '{"version":1,"node":{"t":"cond","path":["noSuchField"],'
        '"op":"eq","value":{"k":"str","v":"x"}}}';
    late String id;
    await tester.runAsync(() async {
      id = await repo.create(
        diverId: 'me',
        subject: RuleSubject.dives,
        name: 'Broken',
        triggers: const {RuleTrigger.afterEdit},
        condition: null,
        actions: const [AppendDiveNotesAction('x')],
      );
      await db.customStatement(
        "UPDATE rules SET condition_json = '$stored' WHERE id = '$id'",
      );
    });
    await pumpEditor(tester, ruleId: id);
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(find.textContaining('Add a condition'), findsNothing);
  });

  testWidgets('a site rule shows the site note with no condition (#4411)', (
    tester,
  ) async {
    const note =
        'On an edit, a rule runs only when the save makes its condition '
        'true. Add a condition for it to run after edits.';
    await pumpEditor(tester);
    await tester.tap(find.text('Sites'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('After editing a site'));
    await tester.tap(find.text('After editing a site'));
    await tester.pumpAndSettle();
    expect(find.text(note), findsOneWidget);
  });
}
