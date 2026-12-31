import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show DiveProfilePoint;
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_search_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/active_filter_chips.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_summary_widget.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/show_refine_panel.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/explore/presentation/providers/explore_name_index_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart'
    show diveListViewModeProvider;
import 'package:submersion/shared/selection/selection_app_bar.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// Records whose dives each page query asked for.
///
/// [DiveRepository]'s only public constructor is a factory, so this delegates.
class _RecordingRepository implements DiveRepository {
  final _inner = DiveRepository();
  final owners = <String?>[];

  @override
  Future<List<DiveSummary>> getDiveSummaries({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    DiveSummaryCursor? cursor,
    int? offset,
    int limit = 50,
    SortState<DiveSortField>? sort,
    Set<String> disabledSafetyRules = const {},
    bool loggedOnly = false,
  }) {
    owners.add(diverId);
    return _inner.getDiveSummaries(
      diverId: diverId,
      filter: filter,
      cursor: cursor,
      offset: offset,
      limit: limit,
      sort: sort,
      disabledSafetyRules: disabledSafetyRules,
      loggedOnly: loggedOnly,
    );
  }

  @override
  Future<int> getDiveCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _inner.getDiveCount(diverId: diverId, filter: filter);

  @override
  Stream<void> watchDiveListChanges() => _inner.watchDiveListChanges();

  @override
  Stream<void> watchTables(Set<String> tables) => _inner.watchTables(tables);

  @override
  Future<Map<String, List<DiveProfilePoint>>> getBatchProfileSummaries(
    List<String> diveIds, {
    int maxSamples = 120,
  }) => _inner.getBatchProfileSummaries(diveIds, maxSamples: maxSamples);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A dive list pushed for a course can show another profile's dives
/// ([pushedDiveOwnerProvider]). Everything on it has to be about that diver,
/// or stand aside: the active diver here is 'me', the list's is 'other'.
void main() {
  setUp(() async {
    final db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id,name,prior_dive_count,created_at,updated_at) "
      "VALUES ('me','Me',NULL,1,1),('other','Other',100,1,1)",
    );
    for (final (id, owner, number) in [
      ('mine', 'me', 42),
      ('theirs', 'other', 42),
      ('theirs2', 'other', 43),
    ]) {
      await db.customStatement(
        'INSERT INTO dives (id,diver_id,dive_number,dive_date_time,max_depth,'
        'created_at,updated_at) VALUES (?,?,?,1000,20,1,1)',
        [id, owner, number],
      );
    }
    for (final (owner, name) in [('me', 'Own'), ('other', 'Their')]) {
      for (final (table, noun) in [
        ('tags', 'tag'),
        ('trips', 'trip'),
        ('dive_sites', 'site'),
        ('dive_centers', 'center'),
        ('dive_computers', 'computer'),
        ('buddies', 'buddy'),
      ]) {
        final dates = table == 'trips' ? ',start_date,end_date' : '';
        final values = table == 'trips' ? ',1,2' : '';
        await db.customStatement(
          'INSERT INTO $table (id,diver_id,name,created_at,updated_at$dates) '
          'VALUES (?,?,?,1,1$values)',
          ['$noun-$owner', owner, '$name $noun'],
        );
      }
      await db.customStatement(
        "INSERT INTO equipment (id,diver_id,name,type,created_at,updated_at) "
        "VALUES (?,?,?,'regulator',1,1)",
        ['gear-$owner', owner, '$name gear'],
      );
      await db.customStatement(
        'INSERT INTO dive_types (id,diver_id,name,created_at,updated_at) '
        'VALUES (?,?,?,1,1)',
        ['type-$owner', owner, '$name type'],
      );
      await db.customStatement(
        'INSERT INTO dive_roles (id,diver_id,name,created_at,updated_at) '
        'VALUES (?,?,?,1,1)',
        ['role-$owner', owner, '$name role'],
      );
      await db.customStatement(
        "INSERT INTO dive_custom_fields (id,dive_id,field_key,field_value,"
        "created_at) VALUES (?,?,?,'x',1)",
        ['field-$owner', owner == 'me' ? 'mine' : 'theirs', '$name field'],
      );
    }
  });
  tearDown(tearDownTestDatabase);

  void setDivers(ProviderContainer c, {required String owner}) {
    (c.read(currentDiverIdProvider.notifier) as MockCurrentDiverIdNotifier)
            .state =
        'me';
    c.read(pushedDiveOwnerProvider.notifier).state = owner;
  }

  Future<ProviderContainer> container() async {
    final c = ProviderContainer(overrides: (await getBaseOverrides()).cast());
    addTearDown(c.dispose);
    setDivers(c, owner: 'other');
    return c;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<ProviderContainer> pumpPage(
    WidgetTester tester, {
    required String owner,
    ListViewMode mode = ListViewMode.detailed,
    Widget page = const DiveListPage(),
    Size size = const Size(1440, 900),
    List<Override> extra = const [],
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => page)],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        overrides: [
          ...await getBaseOverrides(),
          diveListViewModeProvider.overrideWith((ref) => mode),
          ...extra,
        ],
        locale: const Locale('en'),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.byWidget(page)));
    setDivers(c, owner: owner);
    await settle(tester);
    return c;
  }

  group('whole-logbook menu actions', () {
    const actions = {
      'numbering',
      'match_sites',
      'data_quality',
      'fetch_conditions',
    };

    Map<String, bool> enabled() => {
      for (final item
          in find
              .byType(PopupMenuButton<String>)
              .evaluate()
              .expand(
                (e) => (e.widget as PopupMenuButton<String>).itemBuilder(e),
              )
              .whereType<PopupMenuItem<String>>())
        if (actions.contains(item.value)) item.value!: item.enabled,
    };

    for (final (mode, size) in [
      (ListViewMode.detailed, const Size(1440, 900)),
      (ListViewMode.table, const Size(1440, 900)),
      (ListViewMode.detailed, const Size(400, 800)),
    ]) {
      final where = '${mode.name} at ${size.width.toInt()}';

      testWidgets('are off on another diver\'s list, $where', (tester) async {
        await pumpPage(tester, owner: 'other', mode: mode, size: size);
        expect(enabled(), {for (final a in actions) a: false});
      });

      testWidgets('stay on for a list of your own dives, $where', (
        tester,
      ) async {
        await pumpPage(tester, owner: 'me', mode: mode, size: size);
        expect(enabled(), {for (final a in actions) a: true});
      });
    }
  });

  for (final (owner, offered) in [('other', false), ('me', true)]) {
    testWidgets(
      'New Trip and Bulk Edit are ${offered ? "on" : "off"} when the list '
      'belongs to $owner',
      (tester) async {
        await pumpPage(tester, owner: owner, size: const Size(400, 800));
        await enterSelectionViaMenu(tester);
        final bar = tester.widget<SelectionAppBar>(
          find.byType(SelectionAppBar),
        );
        for (final id in ['new_trip', 'bulk_edit']) {
          final action = bar.actions.singleWhere((a) => a.id == id);
          expect(
            action.isEnabledForSelection(1, {'theirs'}),
            offered,
            reason: id,
          );
        }
        // Exporting only reads the checked dives, so it stays.
        expect(
          bar.actions
              .singleWhere((a) => a.id == 'export')
              .isEnabledForSelection(1, {'theirs'}),
          isTrue,
        );
      },
    );
  }

  test('a typed dive number finds the listed diver\'s dive', () async {
    final c = await container();
    final query = diveJumpResultsProvider(TextNode(['42']));
    addTearDown(c.listen(query, (_, _) {}).close);
    expect((await c.read(query.future)).map((d) => d.id), ['theirs']);
  });

  test('Ask resolves names against the listed diver\'s records', () async {
    final c = await container();
    addTearDown(c.listen(exploreNameIndexProvider, (_, _) {}).close);
    final names = (await c.read(
      exploreNameIndexProvider.future,
    )).entries.map((e) => e.label).toSet();
    expect(names, contains('Their tag'));
    expect(names, isNot(contains('Own tag')));
  });

  testWidgets('the unfiltered summary is about the listed diver', (
    tester,
  ) async {
    await pumpPage(tester, owner: 'other', page: const DiveSummaryWidget());
    // Two logged dives and the 100 this diver made before the app.
    expect(find.text('102'), findsOneWidget);
  });

  testWidgets('own filtered summary counts only the active profile', (
    tester,
  ) async {
    final c = await pumpPage(
      tester,
      owner: 'me',
      page: const DiveSummaryWidget(),
    );
    c.read(diveFilterProvider.notifier).state = const DiveFilterState(
      minDepth: 30,
    );
    await settle(tester);
    expect(find.textContaining('Filtered: summarizing 0 of 1'), findsOneWidget);
  });

  testWidgets('the filtered summary counts out of the listed diver\'s dives', (
    tester,
  ) async {
    final c = await pumpPage(
      tester,
      owner: 'other',
      page: const DiveSummaryWidget(),
    );
    c.read(diveFilterProvider.notifier).state = const DiveFilterState(
      minDepth: 30,
    );
    await settle(tester);
    expect(find.text('Filtered: summarizing 0 of 2 dives'), findsOneWidget);
  });

  // In the app a derived provider refreshes on the next frame, so this needs
  // a widget tree: a bare container refreshes it before the queued load runs.
  testWidgets('opening another diver\'s list loads it once, for that diver', (
    tester,
  ) async {
    final repository = _RecordingRepository();
    final c = await pumpPage(
      tester,
      owner: 'me',
      page: Consumer(
        builder: (_, ref, _) =>
            Text('${ref.watch(paginatedDiveListProvider).value?.dives.length}'),
      ),
      extra: [diveRepositoryProvider.overrideWithValue(repository)],
    );
    expect(find.text('1'), findsOneWidget);
    repository.owners.clear();

    // As openDiveList does: the owner, then the filter.
    c.read(pushedDiveOwnerProvider.notifier).state = 'other';
    c.read(diveFilterProvider.notifier).state = const DiveFilterState(
      minDepth: 10,
    );
    await settle(tester);
    expect(find.text('2'), findsOneWidget);
    expect(repository.owners, ['other']);
  });

  testWidgets('computer and buddy chips use the displayed logbook', (
    tester,
  ) async {
    final c = await pumpPage(
      tester,
      owner: 'other',
      page: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => Wrap(
            children: activeDiveFilterChips(context, ref, diveFilterProvider),
          ),
        ),
      ),
    );
    c.read(diveFilterProvider.notifier).state = const DiveFilterState(
      computerId: 'computer-other',
      buddyId: 'buddy-other',
    );
    await settle(tester);
    expect(find.textContaining('Their buddy'), findsOneWidget);
    expect(find.textContaining('Their computer'), findsOneWidget);
    expect(find.textContaining('Own computer'), findsNothing);
  });

  testWidgets('Refine offers the listed diver\'s records', (tester) async {
    final c = await pumpPage(
      tester,
      owner: 'other',
      size: const Size(420, 900),
      extra: [
        diveTypeOrderProvider.overrideWithValue(['type-me', 'type-other']),
        diveRoleOrderProvider.overrideWithValue(['role-me', 'role-other']),
      ],
      page: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showRefinePanel(context, filterProvider: diveFilterProvider),
            child: const Text('open'),
          ),
        ),
      ),
    );
    // The held ids open every group; none is one of either diver's records.
    c.read(diveFilterProvider.notifier).state = const DiveFilterState(
      siteId: 'gone',
      computerId: 'computer-other',
      noBuddyOnly: true,
      favoritesOnly: true,
      customFieldKey: 'Their field',
    );
    await tester.tap(find.text('open'));
    await settle(tester);

    Future<void> reach(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find
            .descendant(
              of: find.byType(Scrollbar).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester);
    }

    await reach(find.widgetWithText(FilterChip, 'Their gear'));
    expect(find.text('Own gear'), findsNothing);
    await reach(find.text('Their computer'));
    await reach(find.widgetWithText(FilterChip, 'Their role'));
    expect(find.text('Own role'), findsNothing);
    await reach(find.widgetWithText(FilterChip, 'Their tag'));
    expect(find.text('Own tag'), findsNothing);
    await reach(find.text('Their field'));

    // Their computer is one of the choices, so Show keeps it.
    await tester.tap(find.textContaining(RegExp(r'^Show \d+ dive')));
    await settle(tester);
    expect(c.read(diveFilterProvider).computerId, 'computer-other');
  });
}
