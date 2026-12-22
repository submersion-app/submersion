import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/services/bulk_site_edit_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_bulk_edit_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/data/services/rule_undo_service.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';

/// Library sites ('lib*') are read-only for the profile; the rest edit.
/// A service whose write always fails, for the error path.
class _FailingService extends BulkSiteEditService {
  _FailingService() : super(stamper: _StubStamper());

  @override
  Future<SiteBulkEditSnapshot> apply(
    SiteBulkEditRequest request, {
    String? actingDiverId,
  }) async => throw StateError('write failed');
}

/// A rule undo that always fails.
class _FailingUndo extends RuleUndoService {
  @override
  Future<RuleUndoResult> undo(String runId) async =>
      throw StateError('undo failed');
}

class _StubStamper extends LibraryEditStamper {
  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async =>
      !siteId.startsWith('lib');

  @override
  Future<void> stamp(
    String siteId,
    Set<String> fields, {
    String? actingDiverId,
  }) async {}
}

void main() {
  late SharedPreferences prefs;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  Future<void> site(
    String id, {
    String? region,
    String? library,
    String? entry,
    String? owner,
  }) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          region: Value(region),
          sharedLibraryId: Value(library),
          entryMethod: Value(entry),
          diverId: Value(owner),
          createdAt: 1000,
          updatedAt: 1000,
        ),
      );

  Future<String?> region(String id) async => (await (db.select(
    db.diveSites,
  )..where((t) => t.id.equals(id))).getSingle()).region;

  Future<void> pump(
    WidgetTester tester,
    List<String> ids, {
    Size size = const Size(1200, 1000),
    BulkSiteEditService? service,
    String? diverId,
    List<dynamic> extra = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final router = GoRouter(
      initialLocation: '/edit',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('home'))),
          routes: [
            GoRoute(
              path: 'edit',
              builder: (context, state) => SiteBulkEditPage(siteIds: ids),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
          bulkSiteEditServiceProvider.overrideWithValue(
            service ?? BulkSiteEditService(stamper: _StubStamper()),
          ),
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
  }

  Future<void> switchOn(WidgetTester tester, String field) async {
    final box = find.descendant(
      of: find.byKey(ValueKey('siteBulk_gate_$field')),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(box);
    await tester.tap(box);
    await tester.pumpAndSettle();
  }

  Future<String?> entry(String id) async => (await (db.select(
    db.diveSites,
  )..where((t) => t.id.equals(id))).getSingle()).entryMethod;

  Future<void> tapIn(WidgetTester tester, String key, String text) async {
    final target = find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.text(text),
    );
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> saveAndConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the count in the title and the three sections', (
    tester,
  ) async {
    await site('a');
    await site('b');
    await pump(tester, ['a', 'b']);
    expect(find.text('Edit 2 sites'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Types and tags'), findsOneWidget);
    expect(find.text('Entry and exit'), findsOneWidget);
  });

  testWidgets('switching on region and typing writes it to every site', (
    tester,
  ) async {
    await site('a', region: 'One');
    await site('b');
    await pump(tester, ['a', 'b']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Baja');
    expect(await region('b'), 'Baja');
    expect(find.text('Updated 2 sites'), findsOneWidget);
  });

  testWidgets('a library site the profile cannot edit is counted and left '
      'alone', (tester) async {
    await site('a');
    await site('lib1', region: 'Kept', library: 'L');
    await pump(tester, ['a', 'lib1']);
    expect(
      find.text("1 library site you can't edit is skipped"),
      findsOneWidget,
    );
    expect(find.text('Edit 1 site'), findsOneWidget);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Baja');
    expect(await region('lib1'), 'Kept');
  });

  testWidgets('all sites read-only shows the message and no Save', (
    tester,
  ) async {
    await site('lib1', library: 'L');
    await pump(tester, ['lib1']);
    expect(
      find.textContaining('None of these sites can be edited'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('siteBulk_save')), findsNothing);
    expect(find.text('Edit 1 site'), findsOneWidget);
  });

  testWidgets('Save with nothing switched on says so and writes nothing', (
    tester,
  ) async {
    await site('a', region: 'One');
    await pump(tester, ['a']);
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Turn on a field to change it on every site.'),
      findsOneWidget,
    );
    expect(find.text('Apply changes?'), findsNothing);
    expect(await region('a'), 'One');
  });

  testWidgets('Undo restores the region', (tester) async {
    await site('a', region: 'One');
    await pump(tester, ['a']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Two',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Two');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await region('a'), 'One');
  });

  testWidgets('phone width lays out without overflow', (tester) async {
    await site('a');
    await pump(tester, ['a'], size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.text('Edit 1 site'), findsOneWidget);
  });

  testWidgets('two quick chip taps both count', (tester) async {
    await site('a');
    await pump(tester, ['a']);
    await switchOn(tester, 'entry');
    Finder chip(String t) => find.descendant(
      of: find.byKey(const ValueKey('siteBulk_gate_entry')),
      matching: find.text(t),
    );
    await tester.ensureVisible(chip('Shore'));
    await tester.tap(chip('Shore'));
    await tester.tap(chip('Boat'));
    await saveAndConfirm(tester);
    final row = await (db.select(
      db.diveSites,
    )..where((t) => t.id.equals('a'))).getSingle();
    expect(row.entryMethod, 'shore,boat');
  });

  testWidgets('no Undo is offered when no site changed', (tester) async {
    await site('a', region: 'Baja');
    await pump(tester, ['a']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(find.text('Updated 0 sites'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('adding a type already on some sites puts it on all', (
    tester,
  ) async {
    await site('a');
    await site('b');
    final classification = SiteClassificationRepository();
    await classification.addTypesToSites({
      'a': ['reef'],
    });
    await pump(tester, ['a', 'b']);
    expect(find.text('on 1 of 2'), findsOneWidget);
    final add = find.descendant(
      of: find.byKey(const ValueKey('siteBulk_types')),
      matching: find.text('Add'),
    );
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Reef')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Add'),
      ),
    );
    await tester.pumpAndSettle();
    await saveAndConfirm(tester);
    final types = await classification.getTypeIdsBySite(['a', 'b']);
    expect(types['a'], ['reef']);
    expect(types['b'], ['reef']);
  });

  testWidgets('removing a method names it and takes it off', (tester) async {
    await site('a', entry: 'shore,boat');
    await pump(tester, ['a']);
    await switchOn(tester, 'entry');
    await tapIn(tester, 'siteBulk_mode_entry', 'Remove');
    await tapIn(tester, 'siteBulk_gate_entry', 'Boat');
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Remove Boat from'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    expect(await entry('a'), 'shore');
  });

  testWidgets('replacing with nothing clears, and Cancel writes nothing', (
    tester,
  ) async {
    await site('a', entry: 'shore');
    await pump(tester, ['a']);
    await switchOn(tester, 'entry');
    await tapIn(tester, 'siteBulk_mode_entry', 'Replace');
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Clear '), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(await entry('a'), 'shore');
    await saveAndConfirm(tester);
    expect(await entry('a'), isNull);
  });

  testWidgets('a failed save says so and keeps the page', (tester) async {
    await site('a', region: 'One');
    await pump(tester, ['a'], service: _FailingService());
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Two',
    );
    await saveAndConfirm(tester);
    expect(find.text('Could not save the changes. Try again.'), findsOneWidget);
    expect(find.text('Edit 1 site'), findsOneWidget);
    expect(await region('a'), 'One');
  });

  testWidgets('Cancel in the types picker adds no type', (tester) async {
    await site('a');
    await pump(tester, ['a']);
    await tapIn(tester, 'siteBulk_types', 'Add');
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Reef')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Cancel')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('siteBulk_types')),
        matching: find.text('Reef'),
      ),
      findsNothing,
    );
  });

  testWidgets('a typed tag goes on every site', (tester) async {
    await site('a');
    await site('b');
    await pump(tester, ['a', 'b']);
    await tapIn(tester, 'siteBulk_tags', 'Add');
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'Macro',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Add'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('siteBulk_tags')),
        matching: find.text('Macro'),
      ),
      findsOneWidget,
    );
    await saveAndConfirm(tester);
    final tags = await SiteClassificationRepository().getTagIdsBySite([
      'a',
      'b',
    ]);
    expect(tags['a'], hasLength(1));
    expect(tags['b'], tags['a']);
  });

  testWidgets('a selection whose sites were all deleted says so, not that '
      'they are read-only', (tester) async {
    await pump(tester, ['gone1', 'gone2']);
    expect(
      find.text('None of the selected sites exist any more.'),
      findsOneWidget,
    );
    expect(find.textContaining('shared site library'), findsNothing);
    expect(find.byKey(const ValueKey('siteBulk_save')), findsNothing);
  });

  group('after-edit rules (#4411)', () {
    /// The diver 'me', the Baja tag, sites a and b (in [region]) and an
    /// after-edit rule tagging a site in Baja.
    Future<void> seedBajaRule({String? region}) async {
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('me', 'me', 0, 0)",
      );
      await db.customStatement(
        "INSERT INTO tags (id, name, created_at, updated_at, applies_to_sites) "
        "VALUES ('baja', 'Baja', 0, 0, 1)",
      );
      await site('a', owner: 'me', region: region);
      await site('b', owner: 'me', region: region);
      await RuleRepository().create(
        diverId: 'me',
        subject: RuleSubject.sites,
        name: 'Tag Baja',
        triggers: const {RuleTrigger.afterEdit},
        condition: ConditionNode(
          FieldPath(['region']),
          QueryOp.eq,
          const StringValue('Baja'),
        ),
        actions: const [
          SiteMembershipAction(SiteCollection.tags, MembershipMode.add, [
            'baja',
          ]),
        ],
      );
    }

    Future<List<String>> tagsOf(String id) async => [
      for (final r
          in await db
              .customSelect(
                'SELECT tag_id FROM site_tags WHERE site_id = ?',
                variables: [Variable.withString(id)],
              )
              .get())
        r.read<String>('tag_id'),
    ];

    Future<void> setRegion(
      WidgetTester tester, {
      List<String> ids = const ['a', 'b'],
      List<dynamic> extra = const [],
    }) async {
      await pump(tester, ids, diverId: 'me', extra: extra);
      await switchOn(tester, 'region');
      await tester.enterText(
        find.byKey(const ValueKey('siteBulk_field_region')),
        'Baja',
      );
      await saveAndConfirm(tester);
    }

    testWidgets('a bulk edit runs the rules and one snackbar names them', (
      tester,
    ) async {
      await seedBajaRule();
      await setRegion(tester);
      expect(await tagsOf('a'), ['baja']);
      expect(await tagsOf('b'), ['baja']);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Updated 2 sites\nRules changed these sites: Tag Baja'),
        findsOneWidget,
      );
    });

    testWidgets('Undo reverses the rules, then the edit', (tester) async {
      await seedBajaRule();
      await setRegion(tester);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await tagsOf('a'), isEmpty);
      expect(await region('a'), isNull);
      final run = await db
          .customSelect('SELECT undone_at FROM rule_runs')
          .getSingle();
      expect(run.read<int?>('undone_at'), isNotNull);
    });

    // Review fix: an edit of one site reads "this site".
    testWidgets('a one-site edit names the rules for this site', (
      tester,
    ) async {
      await seedBajaRule();
      await setRegion(tester, ids: const ['a']);
      expect(
        find.text('Updated 1 site\nRules changed this site: Tag Baja'),
        findsOneWidget,
      );
    });

    // Review fix: a rule undo that fails leaves the edit, and the message
    // names the Undo rather than the save.
    testWidgets('a rule undo that fails leaves the edit and says so', (
      tester,
    ) async {
      await seedBajaRule();
      await setRegion(
        tester,
        extra: [ruleUndoServiceProvider.overrideWithValue(_FailingUndo())],
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await tagsOf('a'), ['baja']);
      expect(await region('a'), 'Baja');
      expect(find.text('Could not undo the edit.'), findsOneWidget);
    });

    // Review fix: a failure line is not a change, so with no site changed
    // there is nothing for Undo to do.
    testWidgets('rules that fail when no site changed offer no Undo', (
      tester,
    ) async {
      await seedBajaRule(region: 'Baja');
      var calls = 0;
      await setRegion(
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
        find.text('Updated 0 sites\nSaved, but your rules could not run.'),
        findsOneWidget,
      );
      expect(find.text('Undo'), findsNothing);
    });
  });
}
