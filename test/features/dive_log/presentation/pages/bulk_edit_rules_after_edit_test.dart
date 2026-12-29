import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_snapshot.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/bulk_dive_edit_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/data/services/rule_undo_service.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../rules/rules_fixture.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import '../../../../helpers/picker_row_tester.dart';

/// A bulk dive edit runs the diver's after-edit rules (#4411): one snackbar
/// says what the edit and the rules did, and its Undo reverses both, the
/// rule run first.
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    await seedRuleDivers(db, ['me']);
    await seedRuleDive(db, 'b1');
    await seedRuleDive(db, 'b2');
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('fav', 'Favourite', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<void> favouriteRule() => RuleRepository().create(
    diverId: 'me',
    subject: RuleSubject.dives,
    name: 'Tag favourites',
    triggers: const {RuleTrigger.afterEdit},
    condition: ConditionNode(
      FieldPath(['favorite']),
      QueryOp.eq,
      const BoolValue(true),
    ),
    actions: const [
      DiveMembershipAction(DiveCollection.tags, MembershipMode.add, ['fav']),
    ],
  );

  Future<List<String>> tagsOf(String id) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT tag_id FROM dive_tags WHERE dive_id = ?',
              variables: [Variable.withString(id)],
            )
            .get())
      r.read<String>('tag_id'),
  ];

  Future<bool> favourite(String id) async =>
      (await db
              .customSelect(
                'SELECT is_favorite FROM dives WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<bool>('is_favorite');

  /// Opens the bulk edit on b1 and b2, sets Favorite on (and, with
  /// [visibility], a Good visibility band), saves and confirms. Returns the
  /// router, for a test that leaves the page.
  Future<GoRouter> bulkFavourite(
    WidgetTester tester, {
    List<dynamic> extra = const [],
    bool visibility = false,
  }) async {
    final router = GoRouter(
      initialLocation: '/dives',
      routes: [
        GoRoute(
          path: '/dives',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('Dive List'))),
          routes: [
            GoRoute(
              path: 'bulk-edit',
              builder: (context, state) =>
                  const BulkDiveEditPage(diveIds: ['b1', 'b2']),
            ),
          ],
        ),
      ],
    );
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveRepositoryProvider.overrideWithValue(repository),
          diveListNotifierProvider.overrideWith(
            (ref) => DiveListNotifier(repository, ref),
          ),
          customTankPresetsProvider.overrideWith((ref) async => []),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          ...extra,
        ].cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/dives/bulk-edit');
    await tester.pumpAndSettle();
    final gate = find.ancestor(
      of: find.text('Favorite'),
      matching: find.byType(BulkFieldGate),
    );
    await tester.ensureVisible(gate);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: gate, matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: gate, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    if (visibility) {
      final visibilityGate = find.ancestor(
        of: find.text('Visibility'),
        matching: find.byType(BulkFieldGate),
      );
      await tester.ensureVisible(visibilityGate);
      await tester.tap(
        find.descendant(of: visibilityGate, matching: find.byType(Checkbox)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: visibilityGate, matching: find.text('Range')),
      );
      await tester.pumpAndSettle();
      await pickFromRow(
        tester,
        find.byType(EnumPickerRow<VisibilityBand>),
        'Good',
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await settleRuleWork(tester, andSettle: false);
    await tester.pump(const Duration(milliseconds: 400));
    return router;
  }

  testWidgets('a bulk edit runs the rules and one snackbar names them', (
    tester,
  ) async {
    await tester.runAsync(favouriteRule);
    await bulkFavourite(tester);
    expect(await tester.runAsync(() => tagsOf('b1')), ['fav']);
    expect(await tester.runAsync(() => tagsOf('b2')), ['fav']);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      find.text('Updated 2 dives\nRules changed these dives: Tag favourites'),
      findsOneWidget,
    );
  });

  testWidgets('Undo reverses the rules, then the edit', (tester) async {
    await tester.runAsync(favouriteRule);
    await bulkFavourite(tester);
    await tester.tap(find.text('Undo'));
    await settleRuleWork(tester, andSettle: false);
    expect(await tester.runAsync(() => tagsOf('b1')), isEmpty);
    expect(await tester.runAsync(() => favourite('b1')), isFalse);
    final undone = await tester.runAsync(
      () => db.customSelect('SELECT undone_at FROM rule_runs').getSingle(),
    );
    expect(undone!.read<int?>('undone_at'), isNotNull);
  });

  testWidgets('with no rule change the snackbar is as before', (tester) async {
    await bulkFavourite(tester);
    expect(find.text('Updated 2 dives'), findsOneWidget);
    expect(await tester.runAsync(() => tagsOf('b1')), isEmpty);
  });

  testWidgets('rules that fail are said in the same snackbar', (tester) async {
    await tester.runAsync(favouriteRule);
    var calls = 0;
    await bulkFavourite(
      tester,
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
    expect(
      find.text('Updated 2 dives\nSaved, but your rules could not run.'),
      findsOneWidget,
    );
    expect(await tester.runAsync(() => favourite('b1')), isTrue);
  });

  // Review fix: the save remembers the visibility mode without the page,
  // so leaving it while the rules run still gets the snackbar and Undo.
  testWidgets('leaving while the rules run still says what was saved', (
    tester,
  ) async {
    final gate = Completer<void>();
    final router = await bulkFavourite(
      tester,
      visibility: true,
      extra: [ruleEngineProvider.overrideWithValue(_GatedEngine(gate))],
    );
    // The edit has committed and the rules are still running: leave.
    router.go('/dives');
    await tester.pumpAndSettle();
    expect(find.byType(BulkDiveEditPage), findsNothing);
    gate.complete();
    await settleRuleWork(tester, andSettle: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Updated 2 dives'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Review fix: a save that fails after the diver left is still said, as
  // a save that succeeds is.
  testWidgets('a save that fails after leaving is still said', (tester) async {
    final gate = Completer<void>();
    final router = await bulkFavourite(
      tester,
      extra: [
        ruleEngineProvider.overrideWithValue(_GatedCheckEngine(gate)),
        bulkDiveEditServiceProvider.overrideWithValue(_FailingApply()),
      ],
    );
    // The before check is still running: leave, then let the write fail.
    router.go('/dives');
    await tester.pumpAndSettle();
    expect(find.byType(BulkDiveEditPage), findsNothing);
    gate.complete();
    await settleRuleWork(tester, andSettle: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Error saving dive'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rule undo that fails leaves the edit', (tester) async {
    await tester.runAsync(favouriteRule);
    await bulkFavourite(
      tester,
      extra: [ruleUndoServiceProvider.overrideWithValue(_FailingUndo())],
    );
    await tester.tap(find.text('Undo'));
    await settleRuleWork(tester, andSettle: false);
    expect(await tester.runAsync(() => favourite('b1')), isTrue);
    expect(await tester.runAsync(() => tagsOf('b1')), ['fav']);
    // The failure waits for the Undo snackbar to finish leaving.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    // Review fix: the Undo has gone, so the message names what failed
    // rather than asking for another try.
    expect(find.text('Could not undo the edit.'), findsOneWidget);
  });
}

/// A rule engine whose edit run waits for [gate], so a test can leave the
/// page while the rules run. Its before check finds rules that matched
/// nothing, and the run changes nothing.
class _GatedEngine extends RuleEngine {
  _GatedEngine(this.gate) : super(names: (_) async => NameIndex(const []));

  final Completer<void> gate;

  @override
  Future<Map<String, Set<String>>?> matchesBeforeEdit({
    required String diverId,
    required RuleSubject subject,
    required Set<String> ids,
  }) async => const {};

  @override
  Future<RuleRunResult> run(RuleRunRequest request) async {
    await gate.future;
    return RuleRunResult.noRules;
  }
}

/// A rule engine whose before check waits for [gate], so a test can leave
/// the page before the write.
class _GatedCheckEngine extends RuleEngine {
  _GatedCheckEngine(this.gate) : super(names: (_) async => NameIndex(const []));

  final Completer<void> gate;

  @override
  Future<Map<String, Set<String>>?> matchesBeforeEdit({
    required String diverId,
    required RuleSubject subject,
    required Set<String> ids,
  }) async {
    await gate.future;
    return null;
  }
}

/// A bulk dive edit whose write always fails.
class _FailingApply extends Fake implements BulkDiveEditService {
  @override
  Future<BulkEditSnapshot> apply(BulkEditRequest req) async =>
      throw StateError('write failed');
}

/// A rule undo that always fails.
class _FailingUndo extends RuleUndoService {
  @override
  Future<RuleUndoResult> undo(String runId) async =>
      throw StateError('undo failed');
}
